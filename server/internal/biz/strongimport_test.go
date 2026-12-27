package biz

import (
	"context"
	"encoding/json"
	"errors"
	"slices"
	"strconv"
	"testing"
	"time"

	"github.com/stretchr/testify/require"

	"github.com/kdimtricp/setlog/server/internal/model/setlog"
)

func jsonEncode(entity setlog.Entity) ([]byte, error) {
	return json.Marshal(entity)
}

func jsonDecode(kind setlog.EntityKind, payload []byte) (setlog.Entity, error) {
	switch kind {
	case setlog.KindExercise:
		return unmarshalAs[setlog.Exercise](payload)
	case setlog.KindTemplate:
		return unmarshalAs[setlog.Template](payload)
	case setlog.KindWorkout:
		return unmarshalAs[setlog.Workout](payload)
	case setlog.KindWorkoutExercise:
		return unmarshalAs[setlog.WorkoutExercise](payload)
	default:
		return unmarshalAs[setlog.Set](payload)
	}
}

func unmarshalAs[E setlog.Entity](payload []byte) (setlog.Entity, error) {
	var entity E
	err := json.Unmarshal(payload, &entity)

	return entity, err
}

type failingStore struct {
	fakeStore
	failCall int
}

func (f *failingStore) AppendEvents(ctx context.Context, events []setlog.Event) (setlog.AppendResult, error) {
	res, err := f.fakeStore.AppendEvents(ctx, events)
	if len(f.appends) == f.failCall {
		return setlog.AppendResult{}, errors.New("disk full")
	}

	return res, err
}

func newImport(store EventStore) *StrongImport {
	return NewStrongImport(NewEventLog(store, jsonDecode), jsonEncode)
}

type mapped struct {
	OccurredAt time.Time
	Kind       setlog.EntityKind
	Entity     setlog.Entity
}

func mappedOf(events []setlog.Event) []mapped {
	out := make([]mapped, 0, len(events))
	for _, e := range events {
		out = append(out, mapped{OccurredAt: e.OccurredAt, Kind: e.Kind, Entity: e.Entity})
	}

	return out
}

func historyRow(local, workout string, d time.Duration, exercise string, typ setlog.SetType) setlog.HistoryRow {
	start, err := time.Parse(time.DateTime, local)
	if err != nil {
		panic(err)
	}

	return setlog.HistoryRow{
		LocalStart: start, WorkoutName: workout, Duration: d, ExerciseName: exercise, Type: typ,
	}
}

func generatedHistory(workouts, setsPerWorkout int) setlog.History {
	base := time.Date(2026, 1, 1, 0, 0, 0, 0, time.UTC)
	var rows []setlog.HistoryRow
	for w := range workouts {
		for range setsPerWorkout {
			rows = append(rows, setlog.HistoryRow{
				LocalStart: base.Add(time.Duration(w) * time.Hour), WorkoutName: "legs", Duration: time.Hour,
				ExerciseName: "Squat", Type: setlog.SetTypeNormal, WeightKg: 100, Reps: 5,
			})
		}
	}

	return setlog.History{SHA256: "abc", Rows: rows}
}

func belgrade(t *testing.T) *time.Location {
	t.Helper()

	loc, err := time.LoadLocation("Europe/Belgrade")
	require.NoError(t, err)

	return loc
}

func mixedHistory() setlog.History {
	late := func(exercise string, typ setlog.SetType) setlog.HistoryRow {
		return historyRow("2026-09-01 18:00:00", "legs", time.Hour, exercise, typ)
	}
	early := func(exercise string, typ setlog.SetType) setlog.HistoryRow {
		return historyRow("2026-08-25 07:00:00", "legs", 45*time.Minute, exercise, typ)
	}
	rows := []setlog.HistoryRow{
		late("Squat", setlog.SetTypeWarmup),
		late("Squat", setlog.SetTypeNormal),
		late("Plank", setlog.SetTypeNormal),
		late("Squat", setlog.SetTypeDrop),
		early("Pull Up", setlog.SetTypeNormal),
		early("Squat", setlog.SetTypeFailure),
		early("Pull Up", setlog.SetTypeNormal),
	}
	rows[0].WeightKg, rows[0].Reps = 20, 10
	rows[1].WeightKg, rows[1].Reps, rows[1].WorkoutNotes, rows[1].Notes = 60, 5, "heavy", "belt"
	rows[2].DurationSec, rows[2].WorkoutNotes = 60, "ignored"
	rows[3].WeightKg, rows[3].Reps, rows[3].Notes = 62.5, 4, "ignored"
	rows[4].Reps, rows[4].WorkoutNotes = 8, "early"
	rows[5].WeightKg, rows[5].Reps, rows[5].RPE = 50, 5, 8.5
	rows[6].WeightKg, rows[6].Reps, rows[6].DistanceM, rows[6].WorkoutNotes = 10, 6, 1.5, "late"

	return setlog.History{SHA256: "abc", Rows: rows}
}

func TestImportMapsHistory(t *testing.T) {
	store := &fakeStore{}
	h := mixedHistory()
	lateAt := time.Date(2026, 9, 1, 16, 0, 0, 0, time.UTC)
	earlyAt := time.Date(2026, 8, 25, 5, 0, 0, 0, time.UTC)
	squat, plank, pullUp := exerciseID("Squat"), exerciseID("Plank"), exerciseID("Pull Up")
	lateW, earlyW := workoutID(h.Rows[0]), workoutID(h.Rows[4])
	lateSquat, latePlank := workoutExerciseID(lateW, squat), workoutExerciseID(lateW, plank)
	earlyPullUp, earlySquat := workoutExerciseID(earlyW, pullUp), workoutExerciseID(earlyW, squat)
	set := func(we string, pos int32, at time.Time, s setlog.Set) mapped {
		s.ID, s.WorkoutExerciseID, s.Position, s.CompletedAt = importID("set", we, strconv.Itoa(int(pos))), we, pos, at
		return mapped{at, setlog.KindSet, s}
	}

	_, err := newImport(store).Import(context.Background(), h, setlog.ImportOptions{Location: belgrade(t)})

	require.NoError(t, err)
	require.Len(t, store.appends, 1)
	require.Equal(t, []mapped{
		{earlyAt, setlog.KindExercise, setlog.Exercise{
			ID: squat, Name: "Squat", Kind: setlog.ExerciseKindWeightReps, DefaultRestSec: 90, WeightStepKg: 2.5,
		}},
		{lateAt, setlog.KindExercise, setlog.Exercise{
			ID: plank, Name: "Plank", Kind: setlog.ExerciseKindDuration, DefaultRestSec: 90, WeightStepKg: 2.5,
		}},
		{earlyAt, setlog.KindExercise, setlog.Exercise{
			ID: pullUp, Name: "Pull Up", Kind: setlog.ExerciseKindBodyweightReps, DefaultRestSec: 90, WeightStepKg: 2.5,
		}},
		{lateAt, setlog.KindWorkout, setlog.Workout{
			ID: lateW, Name: "legs", StartedAt: lateAt, FinishedAt: lateAt.Add(time.Hour), Notes: "heavy",
		}},
		{earlyAt, setlog.KindWorkout, setlog.Workout{
			ID: earlyW, Name: "legs", StartedAt: earlyAt, FinishedAt: earlyAt.Add(45 * time.Minute), Notes: "early",
		}},
		{lateAt, setlog.KindWorkoutExercise, setlog.WorkoutExercise{
			ID: lateSquat, WorkoutID: lateW, ExerciseID: squat, Position: 1, Notes: "belt",
		}},
		{lateAt, setlog.KindWorkoutExercise, setlog.WorkoutExercise{
			ID: latePlank, WorkoutID: lateW, ExerciseID: plank, Position: 2,
		}},
		{earlyAt, setlog.KindWorkoutExercise, setlog.WorkoutExercise{
			ID: earlyPullUp, WorkoutID: earlyW, ExerciseID: pullUp, Position: 1,
		}},
		{earlyAt, setlog.KindWorkoutExercise, setlog.WorkoutExercise{
			ID: earlySquat, WorkoutID: earlyW, ExerciseID: squat, Position: 2,
		}},
		set(lateSquat, 1, lateAt, setlog.Set{Type: setlog.SetTypeWarmup, WeightKg: 20, Reps: 10}),
		set(lateSquat, 2, lateAt, setlog.Set{Type: setlog.SetTypeNormal, WeightKg: 60, Reps: 5}),
		set(latePlank, 1, lateAt, setlog.Set{Type: setlog.SetTypeNormal, DurationSec: 60}),
		set(lateSquat, 3, lateAt, setlog.Set{Type: setlog.SetTypeDrop, WeightKg: 62.5, Reps: 4}),
		set(earlyPullUp, 1, earlyAt, setlog.Set{Type: setlog.SetTypeNormal, Reps: 8}),
		set(earlySquat, 1, earlyAt, setlog.Set{Type: setlog.SetTypeFailure, WeightKg: 50, Reps: 5, RPE: 8.5}),
		set(earlyPullUp, 2, earlyAt, setlog.Set{Type: setlog.SetTypeNormal, WeightKg: 10, Reps: 6, DistanceM: 1.5}),
	}, mappedOf(store.appends[0]))
}

func TestImportDefaultRest(t *testing.T) {
	rests := func(exercise string, secs ...int32) []setlog.HistoryRest {
		var out []setlog.HistoryRest
		for _, sec := range secs {
			out = append(out, setlog.HistoryRest{ExerciseName: exercise, Sec: sec})
		}

		return out
	}
	cases := []struct {
		name  string
		rests []setlog.HistoryRest
		want  int32
	}{
		{"no timers", nil, 90},
		{"most frequent", rests("Squat", 180, 60, 120, 60), 60},
		{"tie goes to the longer rest", rests("Squat", 120, 60, 60, 120), 120},
		{"zeros do not count", rests("Squat", 0, 0, 45), 45},
		{"only zeros", rests("Squat", 0, 0), 90},
		{"timers of an exercise without sets", rests("Bench Press", 60), 90},
	}
	opts := setlog.ImportOptions{Location: time.UTC, TemplatesFromHistory: true}
	plain := &fakeStore{}
	_, err := newImport(plain).Import(context.Background(), mixedHistory(), opts)
	require.NoError(t, err)

	for _, tc := range cases {
		t.Run(tc.name, func(t *testing.T) {
			store := &fakeStore{}
			h := mixedHistory()
			h.Rests = tc.rests

			_, err := newImport(store).Import(context.Background(), h, opts)

			require.NoError(t, err)
			want := mappedOf(plain.appends[0])
			squat, ok := want[0].Entity.(setlog.Exercise)
			require.True(t, ok)
			require.Equal(t, "Squat", squat.Name)
			squat.DefaultRestSec = tc.want
			want[0].Entity = squat
			require.Equal(t, want, mappedOf(store.appends[0]))
		})
	}
}

func TestInferKind(t *testing.T) {
	cases := []struct {
		name string
		row  setlog.HistoryRow
		want setlog.ExerciseKind
	}{
		{"distance with time and no reps", setlog.HistoryRow{DistanceM: 5000, DurationSec: 1800}, setlog.ExerciseKindDistanceDuration},
		{"distance alone", setlog.HistoryRow{DistanceM: 5000}, setlog.ExerciseKindDistanceDuration},
		{"time and no reps", setlog.HistoryRow{DurationSec: 600}, setlog.ExerciseKindDuration},
		{"time with weight and no reps", setlog.HistoryRow{DurationSec: 60, WeightKg: 20}, setlog.ExerciseKindDuration},
		{"time with reps and no weight", setlog.HistoryRow{DurationSec: 30, Reps: 10}, setlog.ExerciseKindBodyweightReps},
		{"reps and no weight", setlog.HistoryRow{Reps: 8}, setlog.ExerciseKindBodyweightReps},
		{"weight and reps", setlog.HistoryRow{WeightKg: 20, Reps: 8}, setlog.ExerciseKindWeightReps},
		{"nothing filled in", setlog.HistoryRow{}, setlog.ExerciseKindWeightReps},
	}

	for _, tc := range cases {
		t.Run(tc.name, func(t *testing.T) {
			require.Equal(t, tc.want, inferKind(tc.row))
		})
	}
}

func templateHistory() setlog.History {
	pull := func(reps int32) setlog.HistoryRow {
		r := historyRow("2026-09-02 10:00:00", "pull", time.Hour, "Row", setlog.SetTypeNormal)
		r.WeightKg, r.Reps = 60, reps
		return r
	}
	push := func(local, exercise string, typ setlog.SetType, reps int32) setlog.HistoryRow {
		r := historyRow(local, "push", time.Hour, exercise, typ)
		r.WeightKg, r.Reps = 40, reps
		return r
	}
	const latest, older = "2026-09-03 10:00:00", "2026-09-01 10:00:00"

	return setlog.History{SHA256: "abc", Rows: []setlog.HistoryRow{
		pull(10), pull(10),
		push(latest, "Bench", setlog.SetTypeWarmup, 10),
		push(latest, "Bench", setlog.SetTypeNormal, 5),
		push(latest, "Dips", setlog.SetTypeWarmup, 10),
		push(latest, "Bench", setlog.SetTypeNormal, 5),
		push(latest, "Bench", setlog.SetTypeDrop, 8),
		push(latest, "Press", setlog.SetTypeNormal, 6),
		push(latest, "Bench", setlog.SetTypeFailure, 8),
		push(latest, "Dips", setlog.SetTypeWarmup, 10),
		push(latest, "Press", setlog.SetTypeNormal, 8),
		push(latest, "Press", setlog.SetTypeNormal, 6),
		push(older, "Bench", setlog.SetTypeNormal, 3),
		push(older, "Bench", setlog.SetTypeNormal, 3),
	}}
}

func TestImportTemplatesFromHistory(t *testing.T) {
	store := &fakeStore{}
	opts := setlog.ImportOptions{Location: time.UTC, TemplatesFromHistory: true}

	report, err := newImport(store).Import(context.Background(), templateHistory(), opts)

	require.NoError(t, err)
	require.Equal(t, 2, report.Templates)
	events := store.appends[0]
	require.Equal(t, []mapped{
		{time.Date(2026, 9, 2, 10, 0, 0, 0, time.UTC), setlog.KindTemplate, setlog.Template{
			ID: importID("template", "pull"), Name: "pull", Position: 1,
			Items: []setlog.TemplateItem{{
				ExerciseID: exerciseID("Row"), Position: 1, TargetSets: 2, TargetReps: 10,
				Sets: []setlog.TemplateSet{
					{Type: setlog.SetTypeNormal, WeightKg: 60, Reps: 10},
					{Type: setlog.SetTypeNormal, WeightKg: 60, Reps: 10},
				},
			}},
		}},
		{time.Date(2026, 9, 3, 10, 0, 0, 0, time.UTC), setlog.KindTemplate, setlog.Template{
			ID: importID("template", "push"), Name: "push", Position: 2,
			Items: []setlog.TemplateItem{
				{ExerciseID: exerciseID("Bench"), Position: 1, TargetSets: 4, TargetReps: 8, Sets: []setlog.TemplateSet{
					{Type: setlog.SetTypeWarmup, WeightKg: 40, Reps: 10},
					{Type: setlog.SetTypeNormal, WeightKg: 40, Reps: 5},
					{Type: setlog.SetTypeNormal, WeightKg: 40, Reps: 5},
					{Type: setlog.SetTypeDrop, WeightKg: 40, Reps: 8},
					{Type: setlog.SetTypeFailure, WeightKg: 40, Reps: 8},
				}},
				{ExerciseID: exerciseID("Dips"), Position: 2, Sets: []setlog.TemplateSet{
					{Type: setlog.SetTypeWarmup, WeightKg: 40, Reps: 10},
					{Type: setlog.SetTypeWarmup, WeightKg: 40, Reps: 10},
				}},
				{ExerciseID: exerciseID("Press"), Position: 3, TargetSets: 3, TargetReps: 6, Sets: []setlog.TemplateSet{
					{Type: setlog.SetTypeNormal, WeightKg: 40, Reps: 6},
					{Type: setlog.SetTypeNormal, WeightKg: 40, Reps: 8},
					{Type: setlog.SetTypeNormal, WeightKg: 40, Reps: 6},
				}},
			},
		}},
	}, mappedOf(events[len(events)-2:]))

	store = &fakeStore{}
	report, err = newImport(store).Import(context.Background(), templateHistory(), setlog.ImportOptions{Location: time.UTC})

	require.NoError(t, err)
	require.Zero(t, report.Templates)
	for _, e := range store.appends[0] {
		require.NotEqual(t, setlog.KindTemplate, e.Kind)
	}
}

type stableID struct {
	Kind     setlog.EntityKind
	EntityID string
	EventID  string
}

func TestImportIDsAreStable(t *testing.T) {
	squat := func(typ setlog.SetType, weight float64, reps int32) setlog.HistoryRow {
		r := historyRow("2026-08-24 06:24:50", "legs and arms", 48*time.Minute, "Squat (Barbell)", typ)
		r.WeightKg, r.Reps = weight, reps
		return r
	}
	elliptical := historyRow("2026-08-24 06:24:50", "legs and arms", 48*time.Minute, "Elliptical Machine", setlog.SetTypeNormal)
	elliptical.DurationSec = 600
	h := setlog.History{SHA256: "abc", Rows: []setlog.HistoryRow{
		elliptical,
		squat(setlog.SetTypeWarmup, 20, 10),
		squat(setlog.SetTypeWarmup, 40, 8),
		squat(setlog.SetTypeNormal, 50, 8),
	}}
	pick := func(events []setlog.Event) []stableID {
		var out []stableID
		for _, i := range []int{1, 2, 4, 8, 9} {
			out = append(out, stableID{events[i].Kind, events[i].EntityID, events[i].EventID})
		}
		return out
	}
	opts := setlog.ImportOptions{Location: belgrade(t), TemplatesFromHistory: true}

	store := &fakeStore{}
	_, err := newImport(store).Import(context.Background(), h, opts)

	require.NoError(t, err)
	require.Equal(t, int64(1787545490000000000), store.appends[0][8].OccurredAt.UnixNano())
	target, ok := store.appends[0][8].Entity.(setlog.Set)
	require.True(t, ok)
	require.Equal(t, int32(3), target.Position)
	ids := pick(store.appends[0])
	require.Equal(t, []setlog.EntityKind{
		setlog.KindExercise, setlog.KindWorkout, setlog.KindWorkoutExercise, setlog.KindSet, setlog.KindTemplate,
	}, []setlog.EntityKind{ids[0].Kind, ids[1].Kind, ids[2].Kind, ids[3].Kind, ids[4].Kind})
	require.Equal(t, "df3d0527-8ef3-536c-97e0-2dc8050555f0", ids[0].EntityID)
	require.Equal(t, "e21b2697-c207-5f67-8901-9982d68adbb0", ids[1].EntityID)
	require.Equal(t, "5ff4dade-ba1e-57ba-8cf4-c947e7231b11", ids[2].EntityID)
	require.Equal(t, "4e203165-1f64-5ea4-b01f-48433fa5880b", ids[3].EntityID)
	require.Equal(t, "bdc96b25-664e-5f52-9651-5f528413d0a3", ids[3].EventID)
	require.Equal(t, "1259cf25-8c77-5a30-8f66-a4f0d72f4735", ids[4].EntityID)

	utc := &fakeStore{}
	opts.Location = time.UTC
	_, err = newImport(utc).Import(context.Background(), h, opts)

	require.NoError(t, err)
	utcIDs := pick(utc.appends[0])
	for i := range ids {
		require.Equal(t, ids[i].EntityID, utcIDs[i].EntityID)
		require.NotEqual(t, ids[i].EventID, utcIDs[i].EventID)
	}
	require.Equal(t, "933e1eca-a2da-576b-9b87-68f659ee931d", utcIDs[3].EventID)
}

func TestImportIsDeterministic(t *testing.T) {
	first, second := &fakeStore{}, &fakeStore{}
	opts := setlog.ImportOptions{Location: belgrade(t), TemplatesFromHistory: true}

	_, err := newImport(first).Import(context.Background(), mixedHistory(), opts)
	require.NoError(t, err)
	_, err = newImport(second).Import(context.Background(), mixedHistory(), opts)
	require.NoError(t, err)

	require.Len(t, first.appends, 1)
	require.Len(t, first.appends[0], 17)
	require.Equal(t, first.appends, second.appends)
}

func TestImportChunks(t *testing.T) {
	store := &fakeStore{result: setlog.AppendResult{Inserted: 7}}

	report, err := newImport(store).Import(context.Background(), generatedHistory(1, 2342),
		setlog.ImportOptions{Location: time.UTC})

	require.NoError(t, err)
	require.Len(t, store.appends, 3)
	require.Len(t, store.appends[0], 1000)
	require.Len(t, store.appends[1], 1000)
	require.Len(t, store.appends[2], 345)
	seq := int64(0)
	for _, chunk := range store.appends {
		for _, e := range chunk {
			seq++
			require.Equal(t, seq, e.DeviceSeq)
			require.Equal(t, "import:strong:abc", e.DeviceID)
		}
	}
	require.Equal(t, 2345, report.Events)
	require.Equal(t, 21, report.Inserted)
	require.Equal(t, 2342, report.Sets)
	require.Equal(t, 1, report.Workouts)
}

func TestImportRejectsBeforeWriting(t *testing.T) {
	h := generatedHistory(2100, 1)
	beyond := h.Rows[0]
	beyond.LocalStart = time.Date(2300, 1, 1, 0, 0, 0, 0, time.UTC)
	h.Rows = append(h.Rows, beyond)
	store := &fakeStore{}

	_, err := newImport(store).Import(context.Background(), h, setlog.ImportOptions{Location: time.UTC})

	require.ErrorIs(t, err, ErrInvalidEvent)
	require.ErrorContains(t, err, "occurred_at outside int64 nanosecond range")
	require.Empty(t, store.appends)

	ordered := slices.Concat(exerciseEvents(h.Rows, h.Rests, time.UTC), workoutEvents(h.Rows, time.UTC))
	first := slices.IndexFunc(ordered, func(e setlog.Event) bool { return e.OccurredAt.Year() == 2300 })
	require.Equal(t, 2, first/maxAppendBatch)
}

func TestImportReportsPartialWrite(t *testing.T) {
	store := &failingStore{failCall: 2}

	_, err := newImport(store).Import(context.Background(), generatedHistory(1, 2342),
		setlog.ImportOptions{Location: time.UTC})

	require.EqualError(t, err, "append chunk 2 of 3: 1000 events already written, rerun to finish: disk full")
	require.Len(t, store.appends, 2)
}
