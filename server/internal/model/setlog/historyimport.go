package setlog

import "time"

type HistoryRow struct {
	LocalStart   time.Time
	WorkoutName  string
	Duration     time.Duration
	WorkoutNotes string
	ExerciseName string
	Notes        string
	Type         SetType
	WeightKg     float64
	Reps         int32
	DurationSec  int32
	DistanceM    float64
	RPE          float64
}

type HistoryRest struct {
	ExerciseName string
	Sec          int32
}

type History struct {
	SHA256 string
	Rows   []HistoryRow
	Rests  []HistoryRest
}

type ImportOptions struct {
	Location             *time.Location
	TemplatesFromHistory bool
}

type ImportedExercise struct {
	Name string
	Kind ExerciseKind
}

type ImportReport struct {
	Events    int
	Inserted  int
	Workouts  int
	Sets      int
	Templates int
	Exercises []ImportedExercise
}
