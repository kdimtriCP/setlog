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

	rows := make([]setlog.HistoryRow, 0, len(logged))
	for _, l := range logged {
		w := l.Workout
		if w.FinishedAt.IsZero() {
			continue
		}
		local := w.StartedAt.In(loc)
		rows = append(rows, setlog.HistoryRow{
			LocalStart: time.Date(local.Year(), local.Month(), local.Day(),
				local.Hour(), local.Minute(), local.Second(), 0, time.UTC),
			WorkoutName:  w.Name,
			Duration:     w.FinishedAt.Sub(w.StartedAt),
			ExerciseName: l.Exercise.Name,
			Type:         l.Set.Type,
			WeightKg:     l.Set.WeightKg,
			Reps:         l.Set.Reps,
			DurationSec:  l.Set.DurationSec,
			DistanceM:    l.Set.DistanceM,
			RPE:          l.Set.RPE,
		})
	}

	return rows, nil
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
