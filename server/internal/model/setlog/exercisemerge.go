package setlog

type MergeReport struct {
	From             Exercise
	Into             Exercise
	WorkoutExercises int
	Archived         bool
	Events           int
	Inserted         int
}
