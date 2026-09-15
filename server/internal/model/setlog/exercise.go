package setlog

type ExerciseKind int32

const (
	ExerciseKindUnspecified ExerciseKind = iota
	ExerciseKindWeightReps
	ExerciseKindBodyweightReps
	ExerciseKindWeightedBodyweight
	ExerciseKindAssistedBodyweight
	ExerciseKindDuration
	ExerciseKindDistanceDuration
)

type Exercise struct {
	ID             string
	Name           string
	Kind           ExerciseKind
	DefaultRestSec int32
	WeightStepKg   float64
	Notes          string
	Archived       bool
}

func (x Exercise) EntityID() string {
	return x.ID
}
