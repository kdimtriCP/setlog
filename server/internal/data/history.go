package data

import (
	"context"
	"database/sql"
	"fmt"
	"time"

	"github.com/kdimtricp/setlog/server/internal/model/setlog"
)

const selectLogSize = `SELECT count(*) FROM events`

const selectLastDeviceSeq = `SELECT COALESCE(MAX(device_seq), 0) FROM events WHERE device_id = ?`

const selectExercises = `
SELECT id, name, kind, default_rest_sec, weight_step_kg, notes, archived
FROM exercises WHERE deleted = 0 ORDER BY archived, name, id`

const selectWorkoutExercisesOf = `
SELECT id, workout_id, exercise_id, position, superset_group, notes
FROM workout_exercises WHERE deleted = 0 AND exercise_id = ? ORDER BY id`

const selectCompletedSets = `
SELECT w.id, w.name, w.template_id, w.started_at, w.finished_at, w.notes, w.hk_workout_uuid,
       w.activity, w.distance_m, w.source,
       we.id, we.workout_id, we.exercise_id, we.position, we.superset_group, we.notes,
       x.id, x.name, x.kind, x.default_rest_sec, x.weight_step_kg, x.notes, x.archived,
       s.id, s.workout_exercise_id, s.position, s.type, s.weight_kg, s.reps, s.duration_sec,
       s.distance_m, s.rpe, s.completed_at
FROM sets s
JOIN workout_exercises we ON we.id = s.workout_exercise_id AND we.deleted = 0
JOIN workouts w ON w.id = we.workout_id AND w.deleted = 0
JOIN exercises x ON x.id = we.exercise_id AND x.deleted = 0
WHERE s.deleted = 0 AND s.completed_at IS NOT NULL
ORDER BY w.started_at, w.id, we.position, we.id, s.position, s.id`

const selectFinishedActivities = `
SELECT id, name, template_id, started_at, finished_at, notes, hk_workout_uuid, activity, distance_m, source
FROM workouts WHERE deleted = 0 AND activity <> 0 AND finished_at IS NOT NULL ORDER BY started_at, id`

type HistoryStore struct {
	db *sql.DB
}

func NewHistoryStore(db *sql.DB) *HistoryStore {
	return &HistoryStore{db: db}
}

func (s *HistoryStore) LogSize(ctx context.Context) (int64, error) {
	var n int64
	if err := s.db.QueryRowContext(ctx, selectLogSize).Scan(&n); err != nil {
		return 0, fmt.Errorf("count events: %w", err)
	}

	return n, nil
}

func (s *HistoryStore) LastDeviceSeq(ctx context.Context, deviceID string) (int64, error) {
	var seq int64
	if err := s.db.QueryRowContext(ctx, selectLastDeviceSeq, deviceID).Scan(&seq); err != nil {
		return 0, fmt.Errorf("last device_seq of %s: %w", deviceID, err)
	}

	return seq, nil
}

func (s *HistoryStore) Exercises(ctx context.Context) ([]setlog.Exercise, error) {
	rows, err := s.db.QueryContext(ctx, selectExercises)
	if err != nil {
		return nil, fmt.Errorf("select exercises: %w", err)
	}
	defer rows.Close()

	var out []setlog.Exercise
	for rows.Next() {
		var x setlog.Exercise
		if err := rows.Scan(&x.ID, &x.Name, &x.Kind, &x.DefaultRestSec, &x.WeightStepKg, &x.Notes, &x.Archived); err != nil {
			return nil, fmt.Errorf("scan exercise: %w", err)
		}
		out = append(out, x)
	}
	if err := rows.Err(); err != nil {
		return nil, fmt.Errorf("iterate exercises: %w", err)
	}

	return out, nil
}

func (s *HistoryStore) WorkoutExercisesOf(ctx context.Context, exerciseID string) ([]setlog.WorkoutExercise, error) {
	rows, err := s.db.QueryContext(ctx, selectWorkoutExercisesOf, exerciseID)
	if err != nil {
		return nil, fmt.Errorf("select workout exercises of %s: %w", exerciseID, err)
	}
	defer rows.Close()

	var out []setlog.WorkoutExercise
	for rows.Next() {
		var x setlog.WorkoutExercise
		if err := rows.Scan(&x.ID, &x.WorkoutID, &x.ExerciseID, &x.Position, &x.SupersetGroup, &x.Notes); err != nil {
			return nil, fmt.Errorf("scan workout exercise: %w", err)
		}
		out = append(out, x)
	}
	if err := rows.Err(); err != nil {
		return nil, fmt.Errorf("iterate workout exercises: %w", err)
	}

	return out, nil
}

func (s *HistoryStore) CompletedSets(ctx context.Context) ([]setlog.LoggedSet, error) {
	rows, err := s.db.QueryContext(ctx, selectCompletedSets)
	if err != nil {
		return nil, fmt.Errorf("select completed sets: %w", err)
	}
	defer rows.Close()

	var out []setlog.LoggedSet
	for rows.Next() {
		var (
			l                           setlog.LoggedSet
			started, finished, complete sql.NullInt64
		)
		w, we, x, st := &l.Workout, &l.WorkoutExercise, &l.Exercise, &l.Set
		if err := rows.Scan(
			&w.ID, &w.Name, &w.TemplateID, &started, &finished, &w.Notes, &w.HKWorkoutUUID,
			&w.Activity, &w.DistanceM, &w.Source,
			&we.ID, &we.WorkoutID, &we.ExerciseID, &we.Position, &we.SupersetGroup, &we.Notes,
			&x.ID, &x.Name, &x.Kind, &x.DefaultRestSec, &x.WeightStepKg, &x.Notes, &x.Archived,
			&st.ID, &st.WorkoutExerciseID, &st.Position, &st.Type, &st.WeightKg, &st.Reps, &st.DurationSec,
			&st.DistanceM, &st.RPE, &complete,
		); err != nil {
			return nil, fmt.Errorf("scan completed set: %w", err)
		}
		w.StartedAt, w.FinishedAt, st.CompletedAt = timeOrZero(started), timeOrZero(finished), timeOrZero(complete)
		out = append(out, l)
	}
	if err := rows.Err(); err != nil {
		return nil, fmt.Errorf("iterate completed sets: %w", err)
	}

	return out, nil
}

func (s *HistoryStore) FinishedActivities(ctx context.Context) ([]setlog.Workout, error) {
	rows, err := s.db.QueryContext(ctx, selectFinishedActivities)
	if err != nil {
		return nil, fmt.Errorf("select finished activities: %w", err)
	}
	defer rows.Close()

	var out []setlog.Workout
	for rows.Next() {
		var (
			w                 setlog.Workout
			started, finished sql.NullInt64
		)
		if err := rows.Scan(
			&w.ID, &w.Name, &w.TemplateID, &started, &finished, &w.Notes, &w.HKWorkoutUUID,
			&w.Activity, &w.DistanceM, &w.Source,
		); err != nil {
			return nil, fmt.Errorf("scan finished activity: %w", err)
		}
		w.StartedAt, w.FinishedAt = timeOrZero(started), timeOrZero(finished)
		out = append(out, w)
	}
	if err := rows.Err(); err != nil {
		return nil, fmt.Errorf("iterate finished activities: %w", err)
	}

	return out, nil
}

func timeOrZero(nanos sql.NullInt64) time.Time {
	if !nanos.Valid {
		return time.Time{}
	}

	return time.Unix(0, nanos.Int64).UTC()
}
