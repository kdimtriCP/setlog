package setlog

import "time"

type SetType int32

const (
	SetTypeUnspecified SetType = iota
	SetTypeNormal
	SetTypeWarmup
	SetTypeDrop
	SetTypeFailure
)

type Workout struct {
	ID            string
	Name          string
	TemplateID    string
	StartedAt     time.Time
	FinishedAt    time.Time
	Notes         string
	HKWorkoutUUID string
}

type WorkoutExercise struct {
	ID            string
	WorkoutID     string
	ExerciseID    string
	Position      int32
	SupersetGroup int32
	Notes         string
}

type Set struct {
	ID                string
	WorkoutExerciseID string
	Position          int32
	Type              SetType
	WeightKg          float64
	Reps              int32
	DurationSec       int32
	DistanceM         float64
	RPE               float64
	CompletedAt       time.Time
}

func (w Workout) EntityID() string {
	return w.ID
}

func (x WorkoutExercise) EntityID() string {
	return x.ID
}

func (s Set) EntityID() string {
	return s.ID
}
