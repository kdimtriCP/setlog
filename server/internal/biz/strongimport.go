package biz

import (
	"cmp"
	"context"
	"fmt"
	"slices"
	"strconv"
	"strings"
	"time"

	"github.com/google/uuid"

	"github.com/kdimtricp/setlog/server/internal/model/setlog"
)

const strongDeviceIDPrefix = "import:strong:"

const (
	importRestSec      = 90
	importWeightStepKg = 2.5
)

var importNamespace = uuid.MustParse("2281007e-d9ed-4132-af8c-6f1dd5cc692b")

type StrongImport struct {
	log    *EventLog
	encode PayloadEncoder
}

func NewStrongImport(log *EventLog, encode PayloadEncoder) *StrongImport {
	return &StrongImport{log: log, encode: encode}
}

func (s *StrongImport) Import(ctx context.Context, h setlog.History, opts setlog.ImportOptions) (setlog.ImportReport, error) {
	events := slices.Concat(
		exerciseEvents(h.Rows, h.Rests, opts.Location),
		workoutEvents(h.Rows, opts.Location),
		workoutExerciseEvents(h.Rows, opts.Location),
		setEvents(h.Rows, opts.Location),
	)
	if opts.TemplatesFromHistory {
		events = append(events, templateEvents(h.Rows, opts.Location)...)
	}

	if err := s.stamp(events, strongDeviceIDPrefix+h.SHA256); err != nil {
		return setlog.ImportReport{}, err
	}
	if _, err := s.log.admit(events); err != nil {
		return setlog.ImportReport{}, err
	}

	inserted, err := s.appendChunks(ctx, events)
	if err != nil {
		return setlog.ImportReport{}, err
	}

	return importReport(events, inserted), nil
}

func (s *StrongImport) stamp(events []setlog.Event, deviceID string) error {
	for i := range events {
		e := &events[i]
		payload, err := s.encode(e.Entity)
		if err != nil {
			return fmt.Errorf("encode %s %s: %w", e.Kind, e.EntityID, err)
		}
		e.EventID = importID("event", e.EntityID, strconv.FormatInt(e.OccurredAt.UnixNano(), 10))
		e.DeviceID = deviceID
		e.DeviceSeq = int64(i + 1)
		e.Payload = payload
	}

	return nil
}

func (s *StrongImport) appendChunks(ctx context.Context, events []setlog.Event) (int, error) {
	chunks := (len(events) + maxAppendBatch - 1) / maxAppendBatch
	inserted := 0
	for start := 0; start < len(events); start += maxAppendBatch {
		res, err := s.log.Append(ctx, events[start:min(start+maxAppendBatch, len(events))])
		if err != nil {
			return 0, fmt.Errorf("append chunk %d of %d: %d events already written, rerun to finish: %w",
				start/maxAppendBatch+1, chunks, start, err)
		}
		inserted += res.Inserted
	}

	return inserted, nil
}

func importReport(events []setlog.Event, inserted int) setlog.ImportReport {
	r := setlog.ImportReport{Events: len(events), Inserted: inserted}
	for _, e := range events {
		switch entity := e.Entity.(type) {
		case setlog.Exercise:
			r.Exercises = append(r.Exercises, setlog.ImportedExercise{Name: entity.Name, Kind: entity.Kind})
		case setlog.Workout:
			r.Workouts++
		case setlog.Set:
			r.Sets++
		case setlog.Template:
			r.Templates++
		}
	}

	return r
}

func exerciseEvents(rows []setlog.HistoryRow, rests []setlog.HistoryRest, loc *time.Location) []setlog.Event {
	var (
		exercises []setlog.Exercise
		occurred  []time.Time
	)
	restSecs := map[string][]int32{}
	for _, rest := range rests {
		if rest.Sec > 0 {
			restSecs[rest.ExerciseName] = append(restSecs[rest.ExerciseName], rest.Sec)
		}
	}
	index := map[string]int{}
	for _, row := range rows {
		id := exerciseID(row.ExerciseName)
		at := startedAt(row, loc)
		i, ok := index[id]
		if !ok {
			index[id] = len(exercises)
			exercises = append(exercises, setlog.Exercise{
				ID: id, Name: row.ExerciseName, Kind: inferKind(row),
				DefaultRestSec: cmp.Or(mode(restSecs[row.ExerciseName]), importRestSec), WeightStepKg: importWeightStepKg,
			})
			occurred = append(occurred, at)
			continue
		}
		if at.Before(occurred[i]) {
			occurred[i] = at
		}
	}

	return upserts(setlog.KindExercise, exercises, occurred)
}

func workoutEvents(rows []setlog.HistoryRow, loc *time.Location) []setlog.Event {
	var (
		workouts []setlog.Workout
		occurred []time.Time
	)
	index := map[string]int{}
	for _, row := range rows {
		id := workoutID(row)
		i, ok := index[id]
		if !ok {
			start := startedAt(row, loc)
			i = len(workouts)
			index[id] = i
			workouts = append(workouts, setlog.Workout{
				ID: id, Name: row.WorkoutName, StartedAt: start, FinishedAt: start.Add(row.Duration),
			})
			occurred = append(occurred, start)
		}
		if workouts[i].Notes == "" {
			workouts[i].Notes = row.WorkoutNotes
		}
	}

	return upserts(setlog.KindWorkout, workouts, occurred)
}

func workoutExerciseEvents(rows []setlog.HistoryRow, loc *time.Location) []setlog.Event {
	var (
		workoutExercises []setlog.WorkoutExercise
		occurred         []time.Time
	)
	index := map[string]int{}
	positions := map[string]int32{}
	for _, row := range rows {
		workout := workoutID(row)
		exercise := exerciseID(row.ExerciseName)
		id := workoutExerciseID(workout, exercise)
		i, ok := index[id]
		if !ok {
			positions[workout]++
			i = len(workoutExercises)
			index[id] = i
			workoutExercises = append(workoutExercises, setlog.WorkoutExercise{
				ID: id, WorkoutID: workout, ExerciseID: exercise, Position: positions[workout],
			})
			occurred = append(occurred, startedAt(row, loc))
		}
		if workoutExercises[i].Notes == "" {
			workoutExercises[i].Notes = row.Notes
		}
	}

	return upserts(setlog.KindWorkoutExercise, workoutExercises, occurred)
}

func setEvents(rows []setlog.HistoryRow, loc *time.Location) []setlog.Event {
	sets := make([]setlog.Set, 0, len(rows))
	occurred := make([]time.Time, 0, len(rows))
	positions := map[string]int32{}
	for _, row := range rows {
		workoutExercise := workoutExerciseID(workoutID(row), exerciseID(row.ExerciseName))
		positions[workoutExercise]++
		position := positions[workoutExercise]
		start := startedAt(row, loc)
		sets = append(sets, setlog.Set{
			ID:                importID("set", workoutExercise, strconv.Itoa(int(position))),
			WorkoutExerciseID: workoutExercise,
			Position:          position,
			Type:              row.Type,
			WeightKg:          row.WeightKg,
			Reps:              row.Reps,
			DurationSec:       row.DurationSec,
			DistanceM:         row.DistanceM,
			RPE:               row.RPE,
			CompletedAt:       start,
		})
		occurred = append(occurred, start)
	}

	return upserts(setlog.KindSet, sets, occurred)
}

func templateEvents(rows []setlog.HistoryRow, loc *time.Location) []setlog.Event {
	var names []string
	latest := map[string]setlog.HistoryRow{}
	for _, row := range rows {
		best, ok := latest[row.WorkoutName]
		if !ok {
			names = append(names, row.WorkoutName)
		}
		if !ok || laterWorkout(row, best, loc) {
			latest[row.WorkoutName] = row
		}
	}

	templates := make([]setlog.Template, 0, len(names))
	occurred := make([]time.Time, 0, len(names))
	for i, name := range names {
		workout := latest[name]
		templates = append(templates, setlog.Template{
			ID: importID("template", name), Name: name, Position: int32(i + 1),
			Items: templateItems(rows, workout),
		})
		occurred = append(occurred, startedAt(workout, loc))
	}

	return upserts(setlog.KindTemplate, templates, occurred)
}

func templateItems(rows []setlog.HistoryRow, workout setlog.HistoryRow) []setlog.TemplateItem {
	var names []string
	reps := map[string][]int32{}
	sets := map[string][]setlog.TemplateSet{}
	for _, row := range rows {
		if !row.LocalStart.Equal(workout.LocalStart) || row.WorkoutName != workout.WorkoutName {
			continue
		}
		if _, ok := reps[row.ExerciseName]; !ok {
			names = append(names, row.ExerciseName)
			reps[row.ExerciseName] = nil
		}
		if row.Type != setlog.SetTypeWarmup {
			reps[row.ExerciseName] = append(reps[row.ExerciseName], row.Reps)
		}
		sets[row.ExerciseName] = append(sets[row.ExerciseName], setlog.TemplateSet{
			Type:        row.Type,
			WeightKg:    row.WeightKg,
			Reps:        row.Reps,
			DurationSec: row.DurationSec,
			DistanceM:   row.DistanceM,
		})
	}

	items := make([]setlog.TemplateItem, 0, len(names))
	for i, name := range names {
		items = append(items, setlog.TemplateItem{
			ExerciseID: exerciseID(name),
			Position:   int32(i + 1),
			TargetSets: int32(len(reps[name])),
			TargetReps: mode(reps[name]),
			Sets:       sets[name],
		})
	}

	return items
}

func laterWorkout(row, than setlog.HistoryRow, loc *time.Location) bool {
	return cmp.Or(
		startedAt(row, loc).Compare(startedAt(than, loc)),
		row.LocalStart.Compare(than.LocalStart),
	) > 0
}

func mode(values []int32) int32 {
	counts := map[int32]int{}
	for _, v := range values {
		counts[v]++
	}

	var best int32
	for v, n := range counts {
		if n > counts[best] || n == counts[best] && v > best {
			best = v
		}
	}

	return best
}

func inferKind(row setlog.HistoryRow) setlog.ExerciseKind {
	switch {
	case row.DistanceM > 0:
		return setlog.ExerciseKindDistanceDuration
	case row.DurationSec > 0 && row.Reps == 0:
		return setlog.ExerciseKindDuration
	case row.WeightKg == 0 && row.Reps > 0:
		return setlog.ExerciseKindBodyweightReps
	default:
		return setlog.ExerciseKindWeightReps
	}
}

func upserts[E setlog.Entity](kind setlog.EntityKind, entities []E, occurred []time.Time) []setlog.Event {
	events := make([]setlog.Event, 0, len(entities))
	for i, entity := range entities {
		events = append(events, setlog.Event{
			OccurredAt: occurred[i],
			Op:         setlog.OpUpsert,
			Kind:       kind,
			EntityID:   entity.EntityID(),
			Entity:     entity,
		})
	}

	return events
}

func startedAt(row setlog.HistoryRow, loc *time.Location) time.Time {
	y, mo, d := row.LocalStart.Date()
	h, mi, s := row.LocalStart.Clock()

	return time.Date(y, mo, d, h, mi, s, row.LocalStart.Nanosecond(), loc).UTC()
}

func exerciseID(name string) string {
	return importID("exercise", name)
}

func workoutID(row setlog.HistoryRow) string {
	return importID("workout", row.LocalStart.Format(time.DateTime), row.WorkoutName)
}

func workoutExerciseID(workout, exercise string) string {
	return importID("workout_exercise", workout, exercise)
}

func importID(parts ...string) string {
	return uuid.NewSHA1(importNamespace, []byte(strings.Join(parts, "\x00"))).String()
}
