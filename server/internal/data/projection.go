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

const upsertWorkout = `
INSERT OR REPLACE INTO workouts
    (id, occurred_at, event_id, deleted, name, template_id, started_at, finished_at, notes, hk_workout_uuid)
VALUES (?, ?, ?, 0, ?, ?, ?, ?, ?, ?)`

const upsertWorkoutExercise = `
INSERT OR REPLACE INTO workout_exercises
    (id, occurred_at, event_id, deleted, workout_id, exercise_id, position, superset_group, notes)
VALUES (?, ?, ?, 0, ?, ?, ?, ?, ?)`

const upsertSet = `
INSERT OR REPLACE INTO sets
    (id, occurred_at, event_id, deleted, workout_exercise_id, position, type, weight_kg, reps,
     duration_sec, distance_m, rpe, completed_at)
VALUES (?, ?, ?, 0, ?, ?, ?, ?, ?, ?, ?, ?, ?)`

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
			x.Name, x.TemplateID, nanosOrNull(x.StartedAt), nanosOrNull(x.FinishedAt), x.Notes, x.HKWorkoutUUID)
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
	for ord, item := range tpl.Items {
		if _, err := tx.ExecContext(ctx, insertTemplateItem, e.EntityID, ord, item.ExerciseID, item.Position,
			item.TargetSets, item.TargetReps, item.RestSec, item.SupersetGroup, item.Notes); err != nil {
			return err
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
