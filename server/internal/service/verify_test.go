package service

import (
	"bytes"
	"testing"
	"time"

	"github.com/stretchr/testify/require"

	"github.com/kdimtricp/setlog/server/internal/model/setlog"
)

func TestWriteSummary(t *testing.T) {
	loc, err := time.LoadLocation("Europe/Belgrade")
	require.NoError(t, err)
	date := time.Date(2026, 9, 7, 4, 25, 17, 0, time.UTC)
	summary := setlog.Summary{
		LogEvents: 275,
		Workouts:  7,
		Sets:      180,
		Exercises: []setlog.Exercise{
			{ID: "ex-1", Name: "Elliptical Machine", Kind: setlog.ExerciseKindDuration},
			{ID: "ex-2", Name: "Squat (Barbell)", Kind: setlog.ExerciseKindWeightReps},
			{ID: "ex-3", Name: "Triceps Dip", Kind: setlog.ExerciseKindBodyweightReps},
			{ID: "ex-4", Name: "Never Done", Kind: setlog.ExerciseKindDistanceDuration},
			{ID: "ex-5", Name: "Back Extension", Kind: setlog.ExerciseKindWeightReps, Archived: true},
		},
		LastSets: map[string]setlog.LastSets{
			"ex-1": {ExerciseID: "ex-1", WorkoutDate: date, Sets: []setlog.Set{{Type: setlog.SetTypeNormal, DurationSec: 600}}},
			"ex-2": {ExerciseID: "ex-2", WorkoutDate: date, Sets: []setlog.Set{
				{Type: setlog.SetTypeWarmup, WeightKg: 20, Reps: 10},
				{Type: setlog.SetTypeNormal, WeightKg: 52.5, Reps: 8, RPE: 8.5},
				{Type: setlog.SetTypeDrop, WeightKg: 30, Reps: 12},
				{Type: setlog.SetTypeFailure, WeightKg: 30, Reps: 6},
			}},
			"ex-3": {ExerciseID: "ex-3", WorkoutDate: date.Add(-48 * time.Hour), Sets: []setlog.Set{
				{Type: setlog.SetTypeNormal, Reps: 12}, {Type: setlog.SetTypeNormal, DistanceM: 400.5}, {Type: setlog.SetTypeNormal},
			}},
		},
	}

	var out bytes.Buffer
	require.NoError(t, writeSummary(&out, summary, loc))
	require.Equal(t, `log: 275 events
workouts: 7
sets: 180
exercises: 4 active, 1 archived
Elliptical Machine → DURATION · ex-1
    last 2026-09-07 06:25:17 · 600s
Squat (Barbell) → WEIGHT_REPS · ex-2
    last 2026-09-07 06:25:17 · W 20kg×10, 52.5kg×8 @8.5, D 30kg×12, F 30kg×6
Triceps Dip → BODYWEIGHT_REPS · ex-3
    last 2026-09-05 06:25:17 · ×12, 400.5m, 0
Never Done → DISTANCE_DURATION · ex-4
    last —
Back Extension → WEIGHT_REPS · ex-5 · archived
    last —
`, out.String())
}
