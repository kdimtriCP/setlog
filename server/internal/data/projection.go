package data

import (
	"context"
	"database/sql"
	"errors"
	"fmt"
	"time"

	"github.com/kdimtricp/setlog/server/internal/model/setlog"
)

var projectionTables = map[setlog.EntityKind]string{
	setlog.KindExercise:        "exercises",
	setlog.KindTemplate:        "templates",
	setlog.KindWorkout:         "workouts",
	setlog.KindWorkoutExercise: "workout_exercises",
	setlog.KindSet:             "sets",
}

var rebuiltTables = []string{
	"exercises", "templates", "template_items", "template_item_sets", "workouts", "workout_exercises", "sets",
}

const selectLog = `
SELECT server_seq, event_id, device_id, device_seq, occurred_at, op, kind, entity_id, payload
FROM events ORDER BY server_seq`

const upsertExercise = `
INSERT OR REPLACE INTO exercises
    (id, occurred_at, event_id, deleted, name, kind, default_rest_sec, weight_step_kg, notes, archived)
VALUES (?, ?, ?, 0, ?, ?, ?, ?, ?, ?)`

const upsertTemplate = `
INSERT OR REPLACE INTO templates (id, occurred_at, event_id, deleted, name, position, archived)
VALUES (?, ?, ?, 0, ?, ?, ?)`

const deleteTemplateItems = `DELETE FROM template_items WHERE template_id = ?`

const insertTemplateItem = `
INSERT INTO template_items
    (template_id, ord, exercise_id, position, target_sets, target_reps, rest_sec, superset_group, notes)
VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?)`

const deleteTemplateItemSets = `DELETE FROM template_item_sets WHERE template_id = ?`

const insertTemplateItemSet = `
INSERT INTO template_item_sets (template_id, item_ord, ord, type, weight_kg, reps, duration_sec, distance_m)
VALUES (?, ?, ?, ?, ?, ?, ?, ?)`

const upsertWorkout = `
INSERT OR REPLACE INTO workouts
    (id, occurred_at, event_id, deleted, name, template_id, started_at, finished_at, notes, hk_workout_uuid,
     activity, distance_m, source)
VALUES (?, ?, ?, 0, ?, ?, ?, ?, ?, ?, ?, ?, ?)`

const upsertWorkoutExercise = `
INSERT OR REPLACE INTO workout_exercises
    (id, occurred_at, event_id, deleted, workout_id, exercise_id, position, superset_group, notes)
VALUES (?, ?, ?, 0, ?, ?, ?, ?, ?)`

const upsertSet = `
INSERT OR REPLACE INTO sets
    (id, occurred_at, event_id, deleted, workout_exercise_id, position, type, weight_kg, reps,
     duration_sec, distance_m, rpe, completed_at)
VALUES (?, ?, ?, 0, ?, ?, ?, ?, ?, ?, ?, ?, ?)`

type ProjectionStore struct {
	db *sql.DB
}

func NewProjectionStore(db *sql.DB) *ProjectionStore {
	return &ProjectionStore{db: db}
}

func (s *ProjectionStore) RebuildProjections(
	ctx context.Context, decode func(setlog.Event) (setlog.Entity, error),
) (int, error) {
	tx, err := s.db.BeginTx(ctx, nil)
	if err != nil {
		return 0, fmt.Errorf("begin rebuild: %w", err)
	}
	defer func() { _ = tx.Rollback() }()

	for _, table := range rebuiltTables {
		if _, err := tx.ExecContext(ctx, "DELETE FROM "+table); err != nil {
			return 0, fmt.Errorf("clear %s: %w", table, err)
		}
	}

	rows, err := tx.QueryContext(ctx, selectLog)
	if err != nil {
		return 0, fmt.Errorf("select log: %w", err)
	}
	events, err := scanEvents(rows)
	rows.Close()
	if err != nil {
		return 0, err
	}

	for _, e := range events {
		if e.Op == setlog.OpUpsert {
			if e.Entity, err = decode(e); err != nil {
				return 0, fmt.Errorf("rebuild event %s: %w", e.EventID, err)
			}
		}
		if err := applyEvent(ctx, tx, e); err != nil {
			return 0, fmt.Errorf("rebuild event %s: %w", e.EventID, err)
		}
	}

	if err := tx.Commit(); err != nil {
		return 0, fmt.Errorf("commit rebuild: %w", err)
	}

	return len(events), nil
}

func applyEvent(ctx context.Context, tx *sql.Tx, e setlog.Event) error {
	table := projectionTables[e.Kind]

	win, err := wins(ctx, tx, table, e)
	if err != nil {
		return err
	}
	if !win {
		return nil
	}

	if e.Op == setlog.OpDelete {
		return writeTombstone(ctx, tx, table, e)
	}

	return writeEntity(ctx, tx, e)
}

func wins(ctx context.Context, tx *sql.Tx, table string, e setlog.Event) (bool, error) {
	var (
		nanos   int64
		eventID string
	)
	err := tx.QueryRowContext(ctx, "SELECT occurred_at, event_id FROM "+table+" WHERE id = ?", e.EntityID).
		Scan(&nanos, &eventID)
	if errors.Is(err, sql.ErrNoRows) {
		return true, nil
	}
	if err != nil {
		return false, fmt.Errorf("read %s version: %w", table, err)
	}

	return e.Version().After(setlog.Version{OccurredAt: time.Unix(0, nanos).UTC(), EventID: eventID}), nil
}

func writeTombstone(ctx context.Context, tx *sql.Tx, table string, e setlog.Event) error {
	if _, err := tx.ExecContext(ctx,
		"INSERT OR REPLACE INTO "+table+" (id, occurred_at, event_id, deleted) VALUES (?, ?, ?, 1)",
		e.EntityID, e.OccurredAt.UTC().UnixNano(), e.EventID); err != nil {
		return fmt.Errorf("tombstone %s: %w", table, err)
	}
	if e.Kind != setlog.KindTemplate {
		return nil
	}
	if _, err := tx.ExecContext(ctx, deleteTemplateItems, e.EntityID); err != nil {
		return fmt.Errorf("delete template items: %w", err)
	}
	if _, err := tx.ExecContext(ctx, deleteTemplateItemSets, e.EntityID); err != nil {
		return fmt.Errorf("delete template item sets: %w", err)
	}

	return nil
}

func writeEntity(ctx context.Context, tx *sql.Tx, e setlog.Event) error {
	at := e.OccurredAt.UTC().UnixNano()

	var err error
	switch x := e.Entity.(type) {
	case setlog.Exercise:
		_, err = tx.ExecContext(ctx, upsertExercise, e.EntityID, at, e.EventID,
			x.Name, x.Kind, x.DefaultRestSec, x.WeightStepKg, x.Notes, x.Archived)
	case setlog.Template:
		err = writeTemplate(ctx, tx, e, x)
	case setlog.Workout:
		_, err = tx.ExecContext(ctx, upsertWorkout, e.EntityID, at, e.EventID,
			x.Name, x.TemplateID, nanosOrNull(x.StartedAt), nanosOrNull(x.FinishedAt), x.Notes, x.HKWorkoutUUID,
			x.Activity, x.DistanceM, x.Source)
	case setlog.WorkoutExercise:
		_, err = tx.ExecContext(ctx, upsertWorkoutExercise, e.EntityID, at, e.EventID,
			x.WorkoutID, x.ExerciseID, x.Position, x.SupersetGroup, x.Notes)
	case setlog.Set:
		_, err = tx.ExecContext(ctx, upsertSet, e.EntityID, at, e.EventID,
			x.WorkoutExerciseID, x.Position, x.Type, x.WeightKg, x.Reps,
			x.DurationSec, x.DistanceM, x.RPE, nanosOrNull(x.CompletedAt))
	default:
		return fmt.Errorf("unexpected entity %T", e.Entity)
	}
	if err != nil {
		return fmt.Errorf("write %s: %w", e.Kind, err)
	}

	return nil
}

func writeTemplate(ctx context.Context, tx *sql.Tx, e setlog.Event, tpl setlog.Template) error {
	if _, err := tx.ExecContext(ctx, upsertTemplate, e.EntityID, e.OccurredAt.UTC().UnixNano(), e.EventID,
		tpl.Name, tpl.Position, tpl.Archived); err != nil {
		return err
	}
	if _, err := tx.ExecContext(ctx, deleteTemplateItems, e.EntityID); err != nil {
		return err
	}
	if _, err := tx.ExecContext(ctx, deleteTemplateItemSets, e.EntityID); err != nil {
		return err
	}
	for itemOrd, item := range tpl.Items {
		if _, err := tx.ExecContext(ctx, insertTemplateItem, e.EntityID, itemOrd, item.ExerciseID, item.Position,
			item.TargetSets, item.TargetReps, item.RestSec, item.SupersetGroup, item.Notes); err != nil {
			return err
		}
		for ord, set := range item.Sets {
			if _, err := tx.ExecContext(ctx, insertTemplateItemSet, e.EntityID, itemOrd, ord,
				set.Type, set.WeightKg, set.Reps, set.DurationSec, set.DistanceM); err != nil {
				return err
			}
		}
	}

	return nil
}

func nanosOrNull(t time.Time) any {
	if t.IsZero() {
		return nil
	}

	return t.UTC().UnixNano()
}
