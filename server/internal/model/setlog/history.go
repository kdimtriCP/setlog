package setlog

import "time"

type LoggedSet struct {
	Workout         Workout
	WorkoutExercise WorkoutExercise
	Exercise        Exercise
	Set             Set
}

type LastSets struct {
	ExerciseID  string
	WorkoutDate time.Time
	Sets        []Set
}

type Summary struct {
	LogEvents int64
	Workouts  int
	Sets      int
	Exercises []Exercise
	LastSets  map[string]LastSets
}
