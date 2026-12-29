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

type ActivityKind int32

const (
	ActivityKindUnspecified ActivityKind = iota
	ActivityKindRunning
	ActivityKindWalking
	ActivityKindHiking
	ActivityKindCycling
	ActivityKindYoga
	ActivityKindPilates
	ActivityKindStretching
	ActivityKindMeditation
	ActivityKindSwimming
	ActivityKindHIIT
	ActivityKindDance
	ActivityKindOther
)

type Workout struct {
	ID            string
	Name          string
	TemplateID    string
	StartedAt     time.Time
	FinishedAt    time.Time
	Notes         string
	HKWorkoutUUID string
	Activity      ActivityKind
	DistanceM     float64
	Source        string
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
