package biz

import (
	"context"
	"testing"
	"time"

	"github.com/stretchr/testify/require"

	"github.com/kdimtricp/setlog/server/internal/model/setlog"
)

type fakeHistoryStore struct {
	size       int64
	exercises  []setlog.Exercise
	logged     []setlog.LoggedSet
	activities []setlog.Workout
	wes        map[string][]setlog.WorkoutExercise
	seq        int64
}

func (f *fakeHistoryStore) LogSize(context.Context) (int64, error) {
	return f.size, nil
}

func (f *fakeHistoryStore) Exercises(context.Context) ([]setlog.Exercise, error) {
	return f.exercises, nil
}

func (f *fakeHistoryStore) CompletedSets(context.Context) ([]setlog.LoggedSet, error) {
	return f.logged, nil
}

func (f *fakeHistoryStore) FinishedActivities(context.Context) ([]setlog.Workout, error) {
	return f.activities, nil
}

func (f *fakeHistoryStore) WorkoutExercisesOf(_ context.Context, exerciseID string) ([]setlog.WorkoutExercise, error) {
	return f.wes[exerciseID], nil
}

func (f *fakeHistoryStore) LastDeviceSeq(context.Context, string) (int64, error) {
	return f.seq, nil
}

var day = time.Date(2026, 9, 1, 4, 30, 15, 0, time.UTC)

func logged(workout setlog.Workout, we, exercise, set string) setlog.LoggedSet {
	return setlog.LoggedSet{
		Workout:         workout,
		WorkoutExercise: setlog.WorkoutExercise{ID: we, WorkoutID: workout.ID, ExerciseID: exercise},
		Exercise:        setlog.Exercise{ID: exercise, Name: "name of " + exercise},
		Set:             setlog.Set{ID: set, WorkoutExerciseID: we, CompletedAt: workout.StartedAt},
	}
}

func TestSummaryCounts(t *testing.T) {
	w1 := setlog.Workout{ID: "w-1", StartedAt: day}
	w2 := setlog.Workout{ID: "w-2", StartedAt: day.Add(48 * time.Hour)}
	exercises := []setlog.Exercise{{ID: "ex-1"}, {ID: "ex-2", Archived: true}, {ID: "ex-3"}}
	store := &fakeHistoryStore{size: 42, exercises: exercises, logged: []setlog.LoggedSet{
		logged(w1, "we-1", "ex-1", "s-1"),
		logged(w1, "we-1", "ex-1", "s-2"),
		logged(w1, "we-2", "ex-2", "s-3"),
		logged(w2, "we-3", "ex-1", "s-4"),
	}}

	s, err := NewHistoryReader(store).Summary(context.Background())
	require.NoError(t, err)
	require.Equal(t, int64(42), s.LogEvents)
	require.Equal(t, 2, s.Workouts)
	require.Equal(t, 4, s.Sets)
	require.Equal(t, exercises, s.Exercises)
	require.Equal(t, map[string]setlog.LastSets{
		"ex-1": {ExerciseID: "ex-1", WorkoutDate: w2.StartedAt, Sets: []setlog.Set{store.logged[3].Set}},
		"ex-2": {ExerciseID: "ex-2", WorkoutDate: w1.StartedAt, Sets: []setlog.Set{store.logged[2].Set}},
	}, s.LastSets)
}

func TestLastSetsPicksLatestWorkout(t *testing.T) {
	early := setlog.Workout{ID: "w-z", StartedAt: day}
	tieLow := setlog.Workout{ID: "w-a", StartedAt: day.Add(time.Hour)}
	tieHigh := setlog.Workout{ID: "w-b", StartedAt: day.Add(time.Hour)}
	in := []setlog.LoggedSet{
		logged(early, "we-1", "ex-1", "s-1"),
		logged(tieLow, "we-2", "ex-1", "s-2"),
		logged(tieHigh, "we-3", "ex-1", "s-3"),
		logged(tieHigh, "we-3", "ex-1", "s-4"),
		logged(tieHigh, "we-4", "ex-2", "s-5"),
		logged(tieHigh, "we-5", "ex-1", "s-6"),
	}

	got := lastSets(in)
	require.Equal(t, tieHigh.StartedAt, got["ex-1"].WorkoutDate)
	require.Equal(t, []setlog.Set{in[2].Set, in[3].Set, in[5].Set}, got["ex-1"].Sets)
	require.Equal(t, []setlog.Set{in[4].Set}, got["ex-2"].Sets)

	got = lastSets([]setlog.LoggedSet{in[2], in[1], in[0]})
	require.Equal(t, []setlog.Set{in[2].Set}, got["ex-1"].Sets)
}

func TestExportRowsWallClockAndDuration(t *testing.T) {
	started := time.Date(2026, 8, 24, 4, 24, 50, 987654321, time.UTC)
	done := setlog.Workout{ID: "w-1", Name: "legs and arms", StartedAt: started, FinishedAt: started.Add(64*time.Minute + 30*time.Second)}
	open := setlog.Workout{ID: "w-2", Name: "open", StartedAt: started.Add(48 * time.Hour)}
	set := logged(done, "we-1", "ex-1", "s-1")
	set.Exercise.Name = "Squat (Barbell)"
	set.Set = setlog.Set{ID: "s-1", Type: setlog.SetTypeWarmup, WeightKg: 20, Reps: 10, DurationSec: 30, DistanceM: 5, RPE: 7.5}
	store := &fakeHistoryStore{logged: []setlog.LoggedSet{set, logged(open, "we-2", "ex-1", "s-2")}}

	rows, err := NewHistoryReader(store).ExportRows(context.Background(), belgrade(t))
	require.NoError(t, err)
	require.Equal(t, []setlog.HistoryRow{{
		LocalStart:   time.Date(2026, 8, 24, 6, 24, 50, 0, time.UTC),
		WorkoutName:  "legs and arms",
		Duration:     64*time.Minute + 30*time.Second,
		ExerciseName: "Squat (Barbell)",
		Type:         setlog.SetTypeWarmup,
		WeightKg:     20,
		Reps:         10,
		DurationSec:  30,
		DistanceM:    5,
		RPE:          7.5,
	}}, rows)
}

func TestExportRowsPlacesActivitiesByStart(t *testing.T) {
	finished := func(id string, started time.Time) setlog.Workout {
		return setlog.Workout{ID: id, Name: "name of " + id, StartedAt: started, FinishedAt: started.Add(time.Hour)}
	}
	activity := func(id string, started time.Time) setlog.Workout {
		w := finished(id, started)
		w.Activity = setlog.ActivityKindRunning
		return w
	}
	run := activity("run", day.Add(24*time.Hour))
	run.FinishedAt = run.StartedAt.Add(30*time.Minute + 12*time.Second + 900*time.Millisecond)
	run.DistanceM = 5012.5
	first, second := finished("w-1", day), finished("w-2", day.Add(48*time.Hour))
	store := &fakeHistoryStore{
		logged: []setlog.LoggedSet{
			logged(first, "we-1", "ex-1", "s-1"),
			logged(first, "we-1", "ex-1", "s-2"),
			logged(second, "we-2", "ex-1", "s-3"),
		},
		activities: []setlog.Workout{
			activity("before", day.Add(-time.Hour)), activity("same", day), run, activity("after", day.Add(72*time.Hour)),
		},
	}

	rows, err := NewHistoryReader(store).ExportRows(context.Background(), time.UTC)
	require.NoError(t, err)
	names := make([]string, 0, len(rows))
	for _, r := range rows {
		names = append(names, r.ExerciseName)
	}
	require.Equal(t, []string{
		"name of before", "name of ex-1", "name of ex-1", "name of same", "name of run", "name of ex-1", "name of after",
	}, names)
	require.Equal(t, setlog.HistoryRow{
		LocalStart:   run.StartedAt,
		WorkoutName:  "name of run",
		Duration:     30*time.Minute + 12*time.Second + 900*time.Millisecond,
		ExerciseName: "name of run",
		Type:         setlog.SetTypeNormal,
		DurationSec:  1812,
		DistanceM:    5012.5,
	}, rows[4])
}
