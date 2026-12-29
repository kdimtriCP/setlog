package data

import (
	"context"
	"database/sql"
	"encoding/json"
	"errors"
	"fmt"
	"math/rand/v2"
	"path/filepath"
	"sync"
	"testing"
	"time"

	"github.com/stretchr/testify/require"

	"github.com/kdimtricp/setlog/server/internal/conf"
	"github.com/kdimtricp/setlog/server/internal/model/setlog"
)

func at(sec int) time.Time {
	return time.Date(2026, 9, 9, 12, 0, 0, 0, time.UTC).Add(time.Duration(sec) * time.Second)
}

func upsert(id string, kind setlog.EntityKind, occurredAt time.Time, entity setlog.Entity) setlog.Event {
	payload, err := json.Marshal(entity)
	if err != nil {
		panic(err)
	}

	return setlog.Event{
		EventID: id, DeviceID: "watch-1", DeviceSeq: 1, OccurredAt: occurredAt,
		Op: setlog.OpUpsert, Kind: kind, EntityID: entity.EntityID(), Payload: payload, Entity: entity,
	}
}

func remove(id string, kind setlog.EntityKind, occurredAt time.Time, entityID string) setlog.Event {
	return setlog.Event{
		EventID: id, DeviceID: "watch-1", DeviceSeq: 1, OccurredAt: occurredAt,
		Op: setlog.OpDelete, Kind: kind, EntityID: entityID,
	}
}

func unmarshalAs[T setlog.Entity](payload []byte) (setlog.Entity, error) {
	var entity T
	err := json.Unmarshal(payload, &entity)

	return entity, err
}

func decodeJSON(e setlog.Event) (setlog.Entity, error) {
	switch e.Kind {
	case setlog.KindExercise:
		return unmarshalAs[setlog.Exercise](e.Payload)
	case setlog.KindTemplate:
		return unmarshalAs[setlog.Template](e.Payload)
	case setlog.KindWorkout:
		return unmarshalAs[setlog.Workout](e.Payload)
	case setlog.KindWorkoutExercise:
		return unmarshalAs[setlog.WorkoutExercise](e.Payload)
	case setlog.KindSet:
		return unmarshalAs[setlog.Set](e.Payload)
	default:
		return nil, fmt.Errorf("no test payload for kind %s", e.Kind)
	}
}

func appendEach(t *testing.T, db *sql.DB, events ...setlog.Event) {
	t.Helper()

	for _, e := range events {
		_, err := NewEventStore(db).AppendEvents(context.Background(), []setlog.Event{e})
		require.NoError(t, err)
	}
}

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

func legs(name string, exerciseIDs ...string) setlog.Template {
	items := make([]setlog.TemplateItem, 0, len(exerciseIDs))
	for _, id := range exerciseIDs {
		items = append(items, setlog.TemplateItem{ExerciseID: id, Sets: []setlog.TemplateSet{{Reps: 5}, {Reps: 6}}})
	}

	return setlog.Template{ID: "tpl-1", Name: name, Items: items}
}

func fixture() []setlog.Event {
	return []setlog.Event{
		upsert("x1", setlog.KindExercise, at(1), setlog.Exercise{ID: "ex-1", Name: "squat"}),
		remove("x2", setlog.KindExercise, at(2), "ex-1"),
		upsert("x3", setlog.KindExercise, at(3), setlog.Exercise{ID: "ex-1", Name: "front squat"}),
		upsert("t1", setlog.KindTemplate, at(1), legs("legs", "ex-1", "ex-2", "ex-3")),
		upsert("t2", setlog.KindTemplate, at(2), legs("legs", "ex-1", "ex-2")),
		upsert("t3a", setlog.KindTemplate, at(3), legs("legs b", "ex-1")),
		remove("t3b", setlog.KindTemplate, at(3), "tpl-1"),
		remove("s1", setlog.KindSet, at(1), "set-1"),
		upsert("s2a", setlog.KindSet, at(2), setlog.Set{ID: "set-1", Reps: 5}),
		upsert("s2b", setlog.KindSet, at(2), setlog.Set{ID: "set-1", Reps: 6}),
	}
}

func fixtureDump() []string {
	return []string{
		fmt.Sprintf("exercises [ex-1 %d x3 0 front squat 0 0 0  0]", at(3).UnixNano()),
		fmt.Sprintf("templates [tpl-1 %d t3b 1  0 0]", at(3).UnixNano()),
		fmt.Sprintf("sets [set-1 %d s2b 0  0 0 0 6 0 0 0 <nil>]", at(2).UnixNano()),
	}
}

func TestUpsertWritesEveryField(t *testing.T) {
	db := openMigrated(t, filepath.Join(t.TempDir(), "setlog.db"))
	started := at(0).Add(123456789)

	appendEach(t, db,
		upsert("x1", setlog.KindExercise, at(1), setlog.Exercise{
			ID: "ex-1", Name: "squat", Kind: setlog.ExerciseKindDuration, DefaultRestSec: 180,
			WeightStepKg: 2.5, Notes: "low bar", Archived: true,
		}),
		upsert("t1", setlog.KindTemplate, at(1), setlog.Template{
			ID: "tpl-1", Name: "legs", Position: 2, Archived: true, Items: []setlog.TemplateItem{{
				ExerciseID: "ex-1", Position: 1, TargetSets: 3, TargetReps: 8, RestSec: 120,
				SupersetGroup: 4, Notes: "top set", Sets: []setlog.TemplateSet{
					{Type: setlog.SetTypeWarmup, WeightKg: 42.5, Reps: 10, DurationSec: 40, DistanceM: 1200.5},
					{Type: setlog.SetTypeNormal, WeightKg: 60, Reps: 8},
				},
			}},
		}),
		upsert("w1", setlog.KindWorkout, at(1), setlog.Workout{
			ID: "w-1", Name: "legs day", TemplateID: "tpl-1", StartedAt: started, FinishedAt: started.Add(time.Hour),
			Notes: "heavy", HKWorkoutUUID: "hk-1", Activity: setlog.ActivityKindYoga, DistanceM: 5012.5, Source: "Strava",
		}),
		upsert("we1", setlog.KindWorkoutExercise, at(1), setlog.WorkoutExercise{
			ID: "we-1", WorkoutID: "w-1", ExerciseID: "ex-1", Position: 2, SupersetGroup: 1, Notes: "belt",
		}),
		upsert("s1", setlog.KindSet, at(1), setlog.Set{
			ID: "set-1", WorkoutExerciseID: "we-1", Position: 3, Type: setlog.SetTypeWarmup, WeightKg: 102.5,
			Reps: 5, DurationSec: 40, DistanceM: 1200.5, RPE: 8.5, CompletedAt: started.Add(time.Minute),
		}),
	)

	x := at(1).UnixNano()
	require.Equal(t, []string{
		fmt.Sprintf("exercises [ex-1 %d x1 0 squat 5 180 2.5 low bar 1]", x),
		fmt.Sprintf("templates [tpl-1 %d t1 0 legs 2 1]", x),
		"template_items [tpl-1 0 ex-1 1 3 8 120 4 top set]",
		"template_item_sets [tpl-1 0 0 2 42.5 10 40 1200.5]",
		"template_item_sets [tpl-1 0 1 1 60 8 0 0]",
		fmt.Sprintf("workouts [w-1 %d w1 0 legs day tpl-1 %d %d heavy hk-1 5 5012.5 Strava]", x, started.UnixNano(), started.Add(time.Hour).UnixNano()),
		fmt.Sprintf("workout_exercises [we-1 %d we1 0 w-1 ex-1 2 1 belt]", x),
		fmt.Sprintf("sets [set-1 %d s1 0 we-1 3 2 102.5 5 40 1200.5 8.5 %d]", x, started.Add(time.Minute).UnixNano()),
	}, dump(t, db))
}

func TestConflictRule(t *testing.T) {
	squat := func(name string) setlog.Exercise { return setlog.Exercise{ID: "ex-1", Name: name} }

	type row struct {
		deleted bool
		name    string
		eventID string
	}

	cases := []struct {
		name   string
		events []setlog.Event
		want   row
	}{
		{"later occurred_at wins, arriving last", []setlog.Event{
			upsert("e1", setlog.KindExercise, at(1), squat("old")),
			upsert("e2", setlog.KindExercise, at(2), squat("new")),
		}, row{false, "new", "e2"}},
		{"later occurred_at wins, arriving first", []setlog.Event{
			upsert("e2", setlog.KindExercise, at(2), squat("new")),
			upsert("e1", setlog.KindExercise, at(1), squat("old")),
		}, row{false, "new", "e2"}},
		{"equal occurred_at, greater event_id wins", []setlog.Event{
			upsert("e2", setlog.KindExercise, at(1), squat("greater")),
			upsert("e1", setlog.KindExercise, at(1), squat("smaller")),
		}, row{false, "greater", "e2"}},
		{"earlier upsert after a delete does not resurrect", []setlog.Event{
			remove("e2", setlog.KindExercise, at(2), "ex-1"),
			upsert("e1", setlog.KindExercise, at(1), squat("old")),
		}, row{true, "", "e2"}},
		{"later upsert after a delete resurrects", []setlog.Event{
			remove("e2", setlog.KindExercise, at(2), "ex-1"),
			upsert("e3", setlog.KindExercise, at(3), squat("back")),
		}, row{false, "back", "e3"}},
	}

	for _, tc := range cases {
		t.Run(tc.name, func(t *testing.T) {
			db := openMigrated(t, filepath.Join(t.TempDir(), "setlog.db"))
			appendEach(t, db, tc.events...)

			var got row
			require.NoError(t, db.QueryRow(`SELECT deleted, name, event_id FROM exercises WHERE id = 'ex-1'`).
				Scan(&got.deleted, &got.name, &got.eventID))
			require.Equal(t, tc.want, got)
		})
	}
}

func TestTombstoneResetsRow(t *testing.T) {
	put := upsert("e1", setlog.KindExercise, at(1), setlog.Exercise{
		ID: "ex-1", Name: "squat", Kind: setlog.ExerciseKindWeightReps, Notes: "low bar",
	})
	del := remove("e2", setlog.KindExercise, at(2), "ex-1")

	first := openMigrated(t, filepath.Join(t.TempDir(), "first.db"))
	appendEach(t, first, put, del)
	second := openMigrated(t, filepath.Join(t.TempDir(), "second.db"))
	appendEach(t, second, del, put)

	want := []string{fmt.Sprintf("exercises [ex-1 %d e2 1  0 0 0  0]", at(2).UnixNano())}
	require.Equal(t, want, dump(t, first))
	require.Equal(t, want, dump(t, second))
}

func templateItems(t *testing.T, db *sql.DB) []string {
	t.Helper()

	rows, err := db.Query(`SELECT exercise_id FROM template_items WHERE template_id = 'tpl-1' ORDER BY ord`)
	require.NoError(t, err)
	defer rows.Close()

	var ids []string
	for rows.Next() {
		var id string
		require.NoError(t, rows.Scan(&id))
		ids = append(ids, id)
	}
	require.NoError(t, rows.Err())

	return ids
}

func TestTemplateItemsFollowWinner(t *testing.T) {
	db := openMigrated(t, filepath.Join(t.TempDir(), "setlog.db"))

	appendEach(t, db, upsert("t1", setlog.KindTemplate, at(1), legs("legs", "ex-1", "ex-2", "ex-3")))
	require.Equal(t, []string{"ex-1", "ex-2", "ex-3"}, templateItems(t, db))

	appendEach(t, db, upsert("t2", setlog.KindTemplate, at(2), legs("legs", "ex-4", "ex-5")))
	require.Equal(t, []string{"ex-4", "ex-5"}, templateItems(t, db))

	appendEach(t, db, upsert("t0", setlog.KindTemplate, at(0), legs("legs", "ex-9")))
	require.Equal(t, []string{"ex-4", "ex-5"}, templateItems(t, db))

	appendEach(t, db, remove("t3", setlog.KindTemplate, at(3), "tpl-1"))
	require.Empty(t, templateItems(t, db))
}

func TestDuplicateEventIDNotProjected(t *testing.T) {
	db := openMigrated(t, filepath.Join(t.TempDir(), "setlog.db"))
	appendEach(t, db, upsert("e1", setlog.KindExercise, at(1), setlog.Exercise{ID: "ex-1", Name: "squat"}))
	before := dump(t, db)

	res, err := NewEventStore(db).AppendEvents(context.Background(), []setlog.Event{
		upsert("e1", setlog.KindExercise, at(5), setlog.Exercise{ID: "ex-1", Name: "bench"}),
	})

	require.NoError(t, err)
	require.Equal(t, 0, res.Inserted)
	require.Equal(t, before, dump(t, db))
}

func TestPermutationsGiveSameState(t *testing.T) {
	rng := rand.New(rand.NewPCG(1, 2))

	for i := range 20 {
		events := fixture()
		rng.Shuffle(len(events), func(a, b int) { events[a], events[b] = events[b], events[a] })

		perEvent := openMigrated(t, filepath.Join(t.TempDir(), "per-event.db"))
		appendEach(t, perEvent, events...)
		require.Equal(t, fixtureDump(), dump(t, perEvent), "permutation %d, one batch per event", i)

		oneBatch := openMigrated(t, filepath.Join(t.TempDir(), "one-batch.db"))
		_, err := NewEventStore(oneBatch).AppendEvents(context.Background(), events)
		require.NoError(t, err)
		require.Equal(t, fixtureDump(), dump(t, oneBatch), "permutation %d, one batch", i)
	}
}

func TestIncrementEqualsRebuild(t *testing.T) {
	db := openMigrated(t, filepath.Join(t.TempDir(), "setlog.db"))
	appendEach(t, db, fixture()...)
	require.Equal(t, fixtureDump(), dump(t, db))

	_, err := db.Exec(`INSERT INTO exercises (id, occurred_at, event_id) VALUES ('stray', 0, 'stray')`)
	require.NoError(t, err)
	_, err = db.Exec(`INSERT INTO templates (id, occurred_at, event_id) VALUES ('stray', 0, 'stray')`)
	require.NoError(t, err)
	_, err = db.Exec(`INSERT INTO template_items
		(template_id, ord, exercise_id, position, target_sets, target_reps, rest_sec, superset_group, notes)
		VALUES ('stray', 0, 'stray', 0, 0, 0, 0, 0, '')`)
	require.NoError(t, err)
	_, err = db.Exec(`INSERT INTO template_item_sets
		(template_id, item_ord, ord, type, weight_kg, reps, duration_sec, distance_m)
		VALUES ('stray', 0, 0, 0, 0, 0, 0, 0)`)
	require.NoError(t, err)
	_, err = db.Exec(`INSERT INTO workouts (id, occurred_at, event_id) VALUES ('stray', 0, 'stray')`)
	require.NoError(t, err)
	_, err = db.Exec(`INSERT INTO workout_exercises (id, occurred_at, event_id) VALUES ('stray', 0, 'stray')`)
	require.NoError(t, err)
	_, err = db.Exec(`INSERT INTO sets (id, occurred_at, event_id) VALUES ('stray', 0, 'stray')`)
	require.NoError(t, err)
	require.Len(t, dump(t, db), len(fixtureDump())+7)

	for range 2 {
		n, err := NewProjectionStore(db).RebuildProjections(context.Background(), decodeJSON)
		require.NoError(t, err)
		require.Equal(t, 10, n)
		require.Equal(t, fixtureDump(), dump(t, db))
	}
}

func TestRebuildRollsBackOnDecodeError(t *testing.T) {
	db := openMigrated(t, filepath.Join(t.TempDir(), "setlog.db"))
	appendEach(t, db, fixture()...)
	failOnT2 := func(e setlog.Event) (setlog.Entity, error) {
		if e.EventID == "t2" {
			return nil, errors.New("cannot parse")
		}

		return decodeJSON(e)
	}

	_, err := NewProjectionStore(db).RebuildProjections(context.Background(), failOnT2)

	require.ErrorContains(t, err, "rebuild event t2: cannot parse")
	require.Equal(t, fixtureDump(), dump(t, db))
}

func TestAppendDuringRebuildWaits(t *testing.T) {
	path := filepath.Join(t.TempDir(), "setlog.db")
	writer := openMigrated(t, path)
	rebuilder, err := Open(conf.Data{SQLitePath: path})
	require.NoError(t, err)
	t.Cleanup(func() { _ = rebuilder.Close() })

	var wg sync.WaitGroup
	errs := make(chan error, 30)
	wg.Add(2)
	go func() {
		defer wg.Done()
		for range 5 {
			_, err := NewProjectionStore(rebuilder).RebuildProjections(context.Background(), decodeJSON)
			errs <- err
		}
	}()
	go func() {
		defer wg.Done()
		for i := range 25 {
			set := setlog.Set{ID: fmt.Sprintf("set-%02d", i), Reps: int32(i)}
			_, err := NewEventStore(writer).AppendEvents(context.Background(), []setlog.Event{
				upsert(fmt.Sprintf("e%02d", i), setlog.KindSet, at(i), set),
			})
			errs <- err
		}
	}()
	wg.Wait()
	close(errs)

	for err := range errs {
		require.NoError(t, err)
	}

	var sets int
	require.NoError(t, writer.QueryRow(`SELECT count(*) FROM sets`).Scan(&sets))
	require.Equal(t, 25, sets)

	settled := dump(t, writer)
	_, err = NewProjectionStore(writer).RebuildProjections(context.Background(), decodeJSON)
	require.NoError(t, err)
	require.Equal(t, settled, dump(t, writer))
}
