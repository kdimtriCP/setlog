package biz

import (
	"context"
	"time"

	"github.com/kdimtricp/setlog/server/internal/model/setlog"
)

type HistoryStore interface {
	LogSize(ctx context.Context) (int64, error)
	Exercises(ctx context.Context) ([]setlog.Exercise, error)
	CompletedSets(ctx context.Context) ([]setlog.LoggedSet, error)
	FinishedActivities(ctx context.Context) ([]setlog.Workout, error)
}

type HistoryReader struct {
	store HistoryStore
}

func NewHistoryReader(store HistoryStore) *HistoryReader {
	return &HistoryReader{store: store}
}

func (h *HistoryReader) Summary(ctx context.Context) (setlog.Summary, error) {
	size, err := h.store.LogSize(ctx)
	if err != nil {
		return setlog.Summary{}, err
	}
	exercises, err := h.store.Exercises(ctx)
	if err != nil {
		return setlog.Summary{}, err
	}
	logged, err := h.store.CompletedSets(ctx)
	if err != nil {
		return setlog.Summary{}, err
	}

	workouts := map[string]bool{}
	for _, l := range logged {
		workouts[l.Workout.ID] = true
	}

	return setlog.Summary{
		LogEvents: size,
		Workouts:  len(workouts),
		Sets:      len(logged),
		Exercises: exercises,
		LastSets:  lastSets(logged),
	}, nil
}

func (h *HistoryReader) ExportRows(ctx context.Context, loc *time.Location) ([]setlog.HistoryRow, error) {
	logged, err := h.store.CompletedSets(ctx)
	if err != nil {
		return nil, err
	}

	activities, err := h.store.FinishedActivities(ctx)
	if err != nil {
		return nil, err
	}

	rows := make([]setlog.HistoryRow, 0, len(logged)+len(activities))
	for _, l := range logged {
		w := l.Workout
		if w.FinishedAt.IsZero() {
			continue
		}
		for len(activities) > 0 && activities[0].StartedAt.Before(w.StartedAt) {
			rows = append(rows, activityRow(activities[0], loc))
			activities = activities[1:]
		}
		row := workoutRow(w, loc)
		row.ExerciseName = l.Exercise.Name
		row.Type = l.Set.Type
		row.WeightKg = l.Set.WeightKg
		row.Reps = l.Set.Reps
		row.DurationSec = l.Set.DurationSec
		row.DistanceM = l.Set.DistanceM
		row.RPE = l.Set.RPE
		rows = append(rows, row)
	}
	for _, w := range activities {
		rows = append(rows, activityRow(w, loc))
	}

	return rows, nil
}

func activityRow(w setlog.Workout, loc *time.Location) setlog.HistoryRow {
	row := workoutRow(w, loc)
	row.ExerciseName = w.Name
	row.Type = setlog.SetTypeNormal
	row.DurationSec = int32(row.Duration / time.Second)
	row.DistanceM = w.DistanceM

	return row
}

func workoutRow(w setlog.Workout, loc *time.Location) setlog.HistoryRow {
	local := w.StartedAt.In(loc)

	return setlog.HistoryRow{
		LocalStart: time.Date(local.Year(), local.Month(), local.Day(),
			local.Hour(), local.Minute(), local.Second(), 0, time.UTC),
		WorkoutName: w.Name,
		Duration:    w.FinishedAt.Sub(w.StartedAt),
	}
}

func lastSets(logged []setlog.LoggedSet) map[string]setlog.LastSets {
	type last struct {
		workout setlog.Workout
		sets    []setlog.Set
	}
	byExercise := map[string]*last{}
	for _, l := range logged {
		id := l.WorkoutExercise.ExerciseID
		cur, ok := byExercise[id]
		if !ok || laterThan(l.Workout, cur.workout) {
			cur = &last{workout: l.Workout}
			byExercise[id] = cur
		}
		if cur.workout.ID == l.Workout.ID {
			cur.sets = append(cur.sets, l.Set)
		}
	}

	out := make(map[string]setlog.LastSets, len(byExercise))
	for id, cur := range byExercise {
		out[id] = setlog.LastSets{ExerciseID: id, WorkoutDate: cur.workout.StartedAt, Sets: cur.sets}
	}

	return out
}

func laterThan(w, than setlog.Workout) bool {
	if !w.StartedAt.Equal(than.StartedAt) {
		return w.StartedAt.After(than.StartedAt)
	}

	return w.ID > than.ID
}
