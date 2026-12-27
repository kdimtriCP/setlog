package main

import (
	"context"
	"database/sql"
	"fmt"
	"path/filepath"
	"testing"
	"time"

	"github.com/stretchr/testify/require"
	"google.golang.org/protobuf/proto"
	"google.golang.org/protobuf/types/known/timestamppb"

	setlogv1 "github.com/kdimtricp/setlog/server/api/setlog/v1"
	"github.com/kdimtricp/setlog/server/internal/biz"
	"github.com/kdimtricp/setlog/server/internal/conf"
	"github.com/kdimtricp/setlog/server/internal/data"
	"github.com/kdimtricp/setlog/server/internal/model/setlog"
	"github.com/kdimtricp/setlog/server/internal/service"
)

var started = time.Date(2026, 9, 9, 18, 0, 0, 0, time.UTC)

func dump(t *testing.T, db *sql.DB) []string {
	t.Helper()

	var out []string
	for _, table := range []string{
		"exercises", "templates", "template_items", "template_item_sets", "workouts", "workout_exercises", "sets",
	} {
		rows, err := db.Query("SELECT * FROM " + table + " ORDER BY 1, 2, 3")
		require.NoError(t, err)
		cols, err := rows.Columns()
		require.NoError(t, err)

		for rows.Next() {
			vals := make([]any, len(cols))
			ptrs := make([]any, len(cols))
			for i := range vals {
				ptrs[i] = &vals[i]
			}
			require.NoError(t, rows.Scan(ptrs...))
			out = append(out, fmt.Sprintf("%s %v", table, vals))
		}
		require.NoError(t, rows.Err())
		require.NoError(t, rows.Close())
	}

	return out
}

func upsert(t *testing.T, id string, kind setlog.EntityKind, entityID string, msg proto.Message) setlog.Event {
	t.Helper()

	payload, err := proto.Marshal(msg)
	require.NoError(t, err)

	return setlog.Event{
		EventID: id, DeviceID: "watch-1", DeviceSeq: 1, OccurredAt: started,
		Op: setlog.OpUpsert, Kind: kind, EntityID: entityID, Payload: payload,
	}
}

func TestRebuildVerb(t *testing.T) {
	cfg := conf.Data{SQLitePath: filepath.Join(t.TempDir(), "setlog.db")}
	require.NoError(t, migrate(context.Background(), cfg))
	db, err := data.Open(cfg)
	require.NoError(t, err)
	t.Cleanup(func() { _ = db.Close() })

	res, err := biz.NewEventLog(data.NewEventStore(db), service.DecodePayload).Append(context.Background(),
		[]setlog.Event{
			upsert(t, "e1", setlog.KindExercise, "ex-1", &setlogv1.Exercise{
				Id: "ex-1", Name: "squat", Kind: setlogv1.ExerciseKind_EXERCISE_KIND_WEIGHT_REPS,
			}),
			upsert(t, "e2", setlog.KindWorkout, "w-1", &setlogv1.Workout{
				Id: "w-1", Name: "legs day", StartedAt: timestamppb.New(started),
			}),
			upsert(t, "e3", setlog.KindWorkoutExercise, "we-1", &setlogv1.WorkoutExercise{
				Id: "we-1", WorkoutId: "w-1", ExerciseId: "ex-1",
			}),
			upsert(t, "e4", setlog.KindSet, "set-1", &setlogv1.Set{
				Id: "set-1", WorkoutExerciseId: "we-1", WeightKg: 100, Reps: 5,
				CompletedAt: timestamppb.New(started.Add(time.Minute)),
			}),
			upsert(t, "e5", setlog.KindSet, "set-2", &setlogv1.Set{
				Id: "set-2", WorkoutExerciseId: "we-1", WeightKg: 100, Reps: 4,
			}),
			{
				EventID: "e6", DeviceID: "watch-1", DeviceSeq: 6, OccurredAt: started.Add(time.Hour),
				Op: setlog.OpDelete, Kind: setlog.KindSet, EntityID: "set-2",
			},
		})
	require.NoError(t, err)
	require.Equal(t, 6, res.Inserted)
	seeded := dump(t, db)
	require.Len(t, seeded, 5)

	require.NoError(t, rebuildProjections(context.Background(), cfg))
	require.Equal(t, seeded, dump(t, db))

	require.NoError(t, rebuildProjections(context.Background(), cfg))
	require.Equal(t, seeded, dump(t, db))
}

func TestRebuildVerbOnEmptyFile(t *testing.T) {
	cfg := conf.Data{SQLitePath: filepath.Join(t.TempDir(), "setlog.db")}

	require.NoError(t, rebuildProjections(context.Background(), cfg))

	db, err := data.Open(cfg)
	require.NoError(t, err)
	t.Cleanup(func() { _ = db.Close() })
	require.Empty(t, dump(t, db))
}
