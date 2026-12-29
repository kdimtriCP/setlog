package data

import (
	"context"
	"database/sql"
	"fmt"
	"path/filepath"
	"testing"
	"time"

	"github.com/stretchr/testify/require"

	"github.com/kdimtricp/setlog/server/internal/model/setlog"
)

func historyDB(t *testing.T, events ...setlog.Event) *sql.DB {
	t.Helper()

	db := openMigrated(t, filepath.Join(t.TempDir(), "setlog.db"))
	appendEach(t, db, events...)

	return db
}

func liveChain(n int, workoutID, exerciseID string, started time.Time) []setlog.Event {
	we := fmt.Sprintf("we-%d", n)
	return []setlog.Event{
		upsert("w"+we, setlog.KindWorkout, at(1), setlog.Workout{ID: workoutID, StartedAt: started}),
		upsert("e"+we, setlog.KindWorkoutExercise, at(1), setlog.WorkoutExercise{
			ID: we, WorkoutID: workoutID, ExerciseID: exerciseID, Position: int32(n),
		}),
		upsert("s"+we, setlog.KindSet, at(1), setlog.Set{
			ID: fmt.Sprintf("set-%d", n), WorkoutExerciseID: we, Position: 1, CompletedAt: started,
		}),
	}
}

func setIDs(logged []setlog.LoggedSet) []string {
	ids := make([]string, 0, len(logged))
	for _, l := range logged {
		ids = append(ids, l.Set.ID)
	}

	return ids
}

func TestCompletedSetsFiltersOrphansAndTombstones(t *testing.T) {
	var events []setlog.Event
	events = append(events,
		upsert("x1", setlog.KindExercise, at(1), setlog.Exercise{ID: "ex-1", Name: "squat"}),
		upsert("x2", setlog.KindExercise, at(1), setlog.Exercise{ID: "ex-old", Name: "old", Archived: true}),
		upsert("x3", setlog.KindExercise, at(1), setlog.Exercise{ID: "ex-gone", Name: "gone"}),
		remove("x4", setlog.KindExercise, at(2), "ex-gone"),
	)
	events = append(events, liveChain(1, "w-1", "ex-1", at(0))...)
	events = append(events, liveChain(2, "w-1", "ex-old", at(0))...)
	events = append(events, liveChain(3, "w-1", "ex-gone", at(0))...)
	events = append(events, liveChain(4, "w-del", "ex-1", at(0))...)
	events = append(events, remove("wdel", setlog.KindWorkout, at(2), "w-del"))
	events = append(events, liveChain(5, "w-1", "ex-1", at(0))...)
	events = append(events, remove("rwe5", setlog.KindWorkoutExercise, at(2), "we-5"))
	events = append(events, liveChain(6, "w-1", "ex-1", at(0))...)
	events = append(events, remove("rset6", setlog.KindSet, at(2), "set-6"))
	events = append(events,
		upsert("open", setlog.KindSet, at(1), setlog.Set{ID: "set-open", WorkoutExerciseID: "we-1", Position: 2}),
		upsert("orphan-set", setlog.KindSet, at(1), setlog.Set{
			ID: "set-orphan", WorkoutExerciseID: "we-missing", Position: 1, CompletedAt: at(0),
		}),
		upsert("orphan-we", setlog.KindWorkoutExercise, at(1), setlog.WorkoutExercise{
			ID: "we-orphan", WorkoutID: "w-missing", ExerciseID: "ex-1",
		}),
		upsert("orphan-we-set", setlog.KindSet, at(1), setlog.Set{
			ID: "set-orphan-we", WorkoutExerciseID: "we-orphan", Position: 1, CompletedAt: at(0),
		}),
	)
	db := historyDB(t, events...)

	logged, err := NewHistoryStore(db).CompletedSets(context.Background())
	require.NoError(t, err)
	require.Equal(t, []string{"set-1", "set-2"}, setIDs(logged))
}

func TestCompletedSetsReadsEveryField(t *testing.T) {
	started := at(0).Add(123456789)
	db := historyDB(t,
		upsert("x1", setlog.KindExercise, at(1), setlog.Exercise{
			ID: "ex-1", Name: "squat", Kind: setlog.ExerciseKindDuration, DefaultRestSec: 180,
			WeightStepKg: 2.5, Notes: "low bar", Archived: true,
		}),
		upsert("w1", setlog.KindWorkout, at(1), setlog.Workout{
			ID: "w-1", Name: "legs day", TemplateID: "tpl-1", StartedAt: started, FinishedAt: started.Add(time.Hour),
			Notes: "heavy", HKWorkoutUUID: "hk-1", Activity: setlog.ActivityKindYoga, DistanceM: 5012.5, Source: "Strava",
		}),
		upsert("we1", setlog.KindWorkoutExercise, at(1), setlog.WorkoutExercise{
			ID: "we-1", WorkoutID: "w-1", ExerciseID: "ex-1", Position: 2, SupersetGroup: 3, Notes: "belt",
		}),
		upsert("s1", setlog.KindSet, at(1), setlog.Set{
			ID: "set-1", WorkoutExerciseID: "we-1", Position: 4, Type: setlog.SetTypeFailure, WeightKg: 102.5,
			Reps: 5, DurationSec: 40, DistanceM: 1200.5, RPE: 8.5, CompletedAt: started.Add(time.Minute),
		}),
	)

	logged, err := NewHistoryStore(db).CompletedSets(context.Background())
	require.NoError(t, err)
	require.Equal(t, []setlog.LoggedSet{{
		Workout: setlog.Workout{
			ID: "w-1", Name: "legs day", TemplateID: "tpl-1", StartedAt: started, FinishedAt: started.Add(time.Hour),
			Notes: "heavy", HKWorkoutUUID: "hk-1", Activity: setlog.ActivityKindYoga, DistanceM: 5012.5, Source: "Strava",
		},
		WorkoutExercise: setlog.WorkoutExercise{
			ID: "we-1", WorkoutID: "w-1", ExerciseID: "ex-1", Position: 2, SupersetGroup: 3, Notes: "belt",
		},
		Exercise: setlog.Exercise{
			ID: "ex-1", Name: "squat", Kind: setlog.ExerciseKindDuration, DefaultRestSec: 180,
			WeightStepKg: 2.5, Notes: "low bar", Archived: true,
		},
		Set: setlog.Set{
			ID: "set-1", WorkoutExerciseID: "we-1", Position: 4, Type: setlog.SetTypeFailure, WeightKg: 102.5,
			Reps: 5, DurationSec: 40, DistanceM: 1200.5, RPE: 8.5, CompletedAt: started.Add(time.Minute),
		},
	}}, logged)
}

func TestCompletedSetsOpenWorkoutHasZeroFinish(t *testing.T) {
	db := historyDB(t, append(liveChain(1, "w-1", "ex-1", at(0)),
		upsert("x1", setlog.KindExercise, at(1), setlog.Exercise{ID: "ex-1", Name: "squat"}))...)

	logged, err := NewHistoryStore(db).CompletedSets(context.Background())
	require.NoError(t, err)
	require.Len(t, logged, 1)
	require.True(t, logged[0].Workout.FinishedAt.IsZero())
}

func TestCompletedSetsOrder(t *testing.T) {
	set := func(id, we string, pos int32) setlog.Event {
		return upsert("e"+id, setlog.KindSet, at(1), setlog.Set{ID: id, WorkoutExerciseID: we, Position: pos, CompletedAt: at(0)})
	}
	we := func(id, w string, pos int32) setlog.Event {
		return upsert("e"+id, setlog.KindWorkoutExercise, at(1), setlog.WorkoutExercise{ID: id, WorkoutID: w, ExerciseID: "ex-1", Position: pos})
	}
	db := historyDB(t,
		upsert("x1", setlog.KindExercise, at(1), setlog.Exercise{ID: "ex-1", Name: "squat"}),
		upsert("w-late", setlog.KindWorkout, at(1), setlog.Workout{ID: "w-a", StartedAt: at(100)}),
		upsert("w-early-b", setlog.KindWorkout, at(1), setlog.Workout{ID: "w-c", StartedAt: at(10)}),
		upsert("w-early-a", setlog.KindWorkout, at(1), setlog.Workout{ID: "w-b", StartedAt: at(10)}),
		we("we-a1", "w-a", 1),
		we("we-c1", "w-c", 1),
		we("we-b2", "w-b", 2),
		we("we-b1", "w-b", 1),
		set("s-a1-1", "we-a1", 1),
		set("s-c1-1", "we-c1", 1),
		set("s-b2-2", "we-b2", 2),
		set("s-b2-1", "we-b2", 1),
		set("s-b1-1", "we-b1", 1),
	)

	logged, err := NewHistoryStore(db).CompletedSets(context.Background())
	require.NoError(t, err)
	require.Equal(t, []string{"s-b1-1", "s-b2-1", "s-b2-2", "s-c1-1", "s-a1-1"}, setIDs(logged))
}

func TestFinishedActivities(t *testing.T) {
	run := setlog.Workout{
		ID: "w-run", Name: "run", TemplateID: "tpl-1", StartedAt: at(20), FinishedAt: at(80),
		Notes: "easy", HKWorkoutUUID: "hk-1", Activity: setlog.ActivityKindRunning, DistanceM: 5012.5, Source: "Strava",
	}
	yoga := setlog.Workout{
		ID: "w-yoga", Name: "yoga", StartedAt: at(10), FinishedAt: at(70), Activity: setlog.ActivityKindYoga,
	}
	open, gone, strength := yoga, yoga, yoga
	open.ID, open.FinishedAt = "w-open", time.Time{}
	gone.ID = "w-gone"
	strength.ID, strength.Activity = "w-strength", setlog.ActivityKindUnspecified
	db := historyDB(t,
		upsert("a", setlog.KindWorkout, at(1), run),
		upsert("b", setlog.KindWorkout, at(1), yoga),
		upsert("c", setlog.KindWorkout, at(1), open),
		upsert("d", setlog.KindWorkout, at(1), gone),
		remove("e", setlog.KindWorkout, at(2), gone.ID),
		upsert("f", setlog.KindWorkout, at(1), strength),
	)

	activities, err := NewHistoryStore(db).FinishedActivities(context.Background())
	require.NoError(t, err)
	require.Equal(t, []setlog.Workout{yoga, run}, activities)
}

func TestExercisesSkipsDeleted(t *testing.T) {
	db := historyDB(t,
		upsert("x1", setlog.KindExercise, at(1), setlog.Exercise{ID: "ex-1", Name: "squat", Kind: setlog.ExerciseKindWeightReps}),
		upsert("x2", setlog.KindExercise, at(1), setlog.Exercise{ID: "ex-2", Name: "bench", Archived: true}),
		upsert("x3", setlog.KindExercise, at(1), setlog.Exercise{ID: "ex-3", Name: "row"}),
		upsert("x4", setlog.KindExercise, at(1), setlog.Exercise{ID: "ex-4", Name: "curl"}),
		remove("x5", setlog.KindExercise, at(2), "ex-4"),
	)

	exercises, err := NewHistoryStore(db).Exercises(context.Background())
	require.NoError(t, err)
	require.Equal(t, []setlog.Exercise{
		{ID: "ex-3", Name: "row"},
		{ID: "ex-1", Name: "squat", Kind: setlog.ExerciseKindWeightReps},
		{ID: "ex-2", Name: "bench", Archived: true},
	}, exercises)
}

func TestWorkoutExercisesOf(t *testing.T) {
	db := historyDB(t,
		upsert("a", setlog.KindWorkoutExercise, at(1), setlog.WorkoutExercise{
			ID: "we-2", WorkoutID: "w-1", ExerciseID: "ex-1", Position: 2, SupersetGroup: 1, Notes: "belt",
		}),
		upsert("b", setlog.KindWorkoutExercise, at(1), setlog.WorkoutExercise{ID: "we-1", WorkoutID: "w-missing", ExerciseID: "ex-1"}),
		upsert("c", setlog.KindWorkoutExercise, at(1), setlog.WorkoutExercise{ID: "we-3", WorkoutID: "w-1", ExerciseID: "ex-2"}),
		upsert("d", setlog.KindWorkoutExercise, at(1), setlog.WorkoutExercise{ID: "we-4", WorkoutID: "w-1", ExerciseID: "ex-1"}),
		remove("e", setlog.KindWorkoutExercise, at(2), "we-4"),
	)

	wes, err := NewHistoryStore(db).WorkoutExercisesOf(context.Background(), "ex-1")
	require.NoError(t, err)
	require.Equal(t, []setlog.WorkoutExercise{
		{ID: "we-1", WorkoutID: "w-missing", ExerciseID: "ex-1"},
		{ID: "we-2", WorkoutID: "w-1", ExerciseID: "ex-1", Position: 2, SupersetGroup: 1, Notes: "belt"},
	}, wes)
}

func TestLogSizeAndLastDeviceSeq(t *testing.T) {
	db := historyDB(t)
	store := NewHistoryStore(db)
	ctx := context.Background()

	n, err := store.LogSize(ctx)
	require.NoError(t, err)
	require.Zero(t, n)
	seq, err := store.LastDeviceSeq(ctx, "cli:host")
	require.NoError(t, err)
	require.Zero(t, seq)

	cli := func(id string, deviceSeq int64) setlog.Event {
		e := remove(id, setlog.KindSet, at(1), "set-"+id)
		e.DeviceID, e.DeviceSeq = "cli:host", deviceSeq
		return e
	}
	other := remove("o", setlog.KindSet, at(1), "set-o")
	other.DeviceSeq = 99
	appendEach(t, db, cli("a", 7), cli("b", 3), other)

	n, err = store.LogSize(ctx)
	require.NoError(t, err)
	require.Equal(t, int64(3), n)
	seq, err = store.LastDeviceSeq(ctx, "cli:host")
	require.NoError(t, err)
	require.Equal(t, int64(7), seq)
}
