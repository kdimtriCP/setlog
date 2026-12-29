package service

import (
	"testing"
	"time"

	"github.com/stretchr/testify/require"
	"google.golang.org/protobuf/proto"
	"google.golang.org/protobuf/types/known/timestamppb"

	setlogv1 "github.com/kdimtricp/setlog/server/api/setlog/v1"
	"github.com/kdimtricp/setlog/server/internal/model/setlog"
)

func marshal(t *testing.T, m proto.Message) []byte {
	t.Helper()

	b, err := proto.Marshal(m)
	require.NoError(t, err)

	return b
}

func TestDecodePayloadRoundTrip(t *testing.T) {
	started := time.Date(2026, 9, 9, 18, 30, 0, 123456789, time.UTC)
	completed := started.Add(90 * time.Second)

	cases := []struct {
		name string
		kind setlog.EntityKind
		msg  proto.Message
		want setlog.Entity
	}{
		{
			name: "exercise",
			kind: setlog.KindExercise,
			msg: &setlogv1.Exercise{
				Id: "ex-1", Name: "squat", Kind: setlogv1.ExerciseKind_EXERCISE_KIND_WEIGHT_REPS,
				DefaultRestSec: 180, WeightStepKg: 2.5, Notes: "low bar", Archived: true,
			},
			want: setlog.Exercise{
				ID: "ex-1", Name: "squat", Kind: setlog.ExerciseKindWeightReps,
				DefaultRestSec: 180, WeightStepKg: 2.5, Notes: "low bar", Archived: true,
			},
		},
		{
			name: "workout with nil started_at maps to zero, finished_at survives",
			kind: setlog.KindWorkout,
			msg: &setlogv1.Workout{
				Id: "w-1", Name: "legs day", TemplateId: "tpl-1", FinishedAt: timestamppb.New(completed),
				Notes: "heavy", HkWorkoutUuid: "hk-1", DistanceM: 5012.5, Source: "Strava",
				Activity: setlogv1.ActivityKind_ACTIVITY_KIND_RUNNING,
			},
			want: setlog.Workout{
				ID: "w-1", Name: "legs day", TemplateID: "tpl-1", FinishedAt: completed,
				Notes: "heavy", HKWorkoutUUID: "hk-1", DistanceM: 5012.5, Source: "Strava",
				Activity: setlog.ActivityKindRunning,
			},
		},
		{
			name: "workout exercise",
			kind: setlog.KindWorkoutExercise,
			msg: &setlogv1.WorkoutExercise{
				Id: "we-1", WorkoutId: "w-1", ExerciseId: "ex-1", Position: 2, SupersetGroup: 1, Notes: "belt",
			},
			want: setlog.WorkoutExercise{
				ID: "we-1", WorkoutID: "w-1", ExerciseID: "ex-1", Position: 2, SupersetGroup: 1, Notes: "belt",
			},
		},
		{
			name: "set keeps nanoseconds of completed_at",
			kind: setlog.KindSet,
			msg: &setlogv1.Set{
				Id: "set-1", WorkoutExerciseId: "we-1", Position: 3, Type: setlogv1.SetType_SET_TYPE_DROP,
				WeightKg: 102.5, Reps: 5, DurationSec: 40, DistanceM: 1200.5, Rpe: 8.5,
				CompletedAt: timestamppb.New(completed),
			},
			want: setlog.Set{
				ID: "set-1", WorkoutExerciseID: "we-1", Position: 3, Type: setlog.SetTypeDrop,
				WeightKg: 102.5, Reps: 5, DurationSec: 40, DistanceM: 1200.5, RPE: 8.5,
				CompletedAt: completed,
			},
		},
	}

	for _, tc := range cases {
		t.Run(tc.name, func(t *testing.T) {
			got, err := DecodePayload(tc.kind, marshal(t, tc.msg))

			require.NoError(t, err)
			require.Equal(t, tc.want, got)
		})
	}
}

func TestDecodePayloadKeepsTemplateItemOrder(t *testing.T) {
	msg := &setlogv1.Template{
		Id: "tpl-1", Name: "legs", Position: 2, Archived: true,
		Items: []*setlogv1.TemplateItem{
			{ExerciseId: "ex-2", Position: 1, TargetSets: 3, TargetReps: 5, RestSec: 180, Notes: "heavy"},
			{ExerciseId: "ex-1", Position: 0, TargetSets: 4, TargetReps: 8, RestSec: 90, SupersetGroup: 1},
		},
	}

	got, err := DecodePayload(setlog.KindTemplate, marshal(t, msg))

	require.NoError(t, err)
	require.Equal(t, setlog.Template{
		ID: "tpl-1", Name: "legs", Position: 2, Archived: true,
		Items: []setlog.TemplateItem{
			{ExerciseID: "ex-2", Position: 1, TargetSets: 3, TargetReps: 5, RestSec: 180, Notes: "heavy"},
			{ExerciseID: "ex-1", Position: 0, TargetSets: 4, TargetReps: 8, RestSec: 90, SupersetGroup: 1},
		},
	}, got)
}

func TestDecodePayloadEnumsMatchContract(t *testing.T) {
	kinds := map[setlogv1.ExerciseKind]setlog.ExerciseKind{
		setlogv1.ExerciseKind_EXERCISE_KIND_UNSPECIFIED:         setlog.ExerciseKindUnspecified,
		setlogv1.ExerciseKind_EXERCISE_KIND_WEIGHT_REPS:         setlog.ExerciseKindWeightReps,
		setlogv1.ExerciseKind_EXERCISE_KIND_BODYWEIGHT_REPS:     setlog.ExerciseKindBodyweightReps,
		setlogv1.ExerciseKind_EXERCISE_KIND_WEIGHTED_BODYWEIGHT: setlog.ExerciseKindWeightedBodyweight,
		setlogv1.ExerciseKind_EXERCISE_KIND_ASSISTED_BODYWEIGHT: setlog.ExerciseKindAssistedBodyweight,
		setlogv1.ExerciseKind_EXERCISE_KIND_DURATION:            setlog.ExerciseKindDuration,
		setlogv1.ExerciseKind_EXERCISE_KIND_DISTANCE_DURATION:   setlog.ExerciseKindDistanceDuration,
	}
	require.Len(t, kinds, len(setlogv1.ExerciseKind_name))
	for wire, want := range kinds {
		got, err := DecodePayload(setlog.KindExercise, marshal(t, &setlogv1.Exercise{Id: "ex-1", Kind: wire}))
		require.NoError(t, err)
		exercise, ok := got.(setlog.Exercise)
		require.True(t, ok, wire.String())
		require.Equal(t, want, exercise.Kind, wire.String())
	}

	types := map[setlogv1.SetType]setlog.SetType{
		setlogv1.SetType_SET_TYPE_UNSPECIFIED: setlog.SetTypeUnspecified,
		setlogv1.SetType_SET_TYPE_NORMAL:      setlog.SetTypeNormal,
		setlogv1.SetType_SET_TYPE_WARMUP:      setlog.SetTypeWarmup,
		setlogv1.SetType_SET_TYPE_DROP:        setlog.SetTypeDrop,
		setlogv1.SetType_SET_TYPE_FAILURE:     setlog.SetTypeFailure,
	}
	require.Len(t, types, len(setlogv1.SetType_name))
	for wire, want := range types {
		got, err := DecodePayload(setlog.KindSet, marshal(t, &setlogv1.Set{Id: "set-1", Type: wire}))
		require.NoError(t, err)
		set, ok := got.(setlog.Set)
		require.True(t, ok, wire.String())
		require.Equal(t, want, set.Type, wire.String())
	}

	activities := map[setlogv1.ActivityKind]setlog.ActivityKind{
		setlogv1.ActivityKind_ACTIVITY_KIND_UNSPECIFIED: setlog.ActivityKindUnspecified,
		setlogv1.ActivityKind_ACTIVITY_KIND_RUNNING:     setlog.ActivityKindRunning,
		setlogv1.ActivityKind_ACTIVITY_KIND_WALKING:     setlog.ActivityKindWalking,
		setlogv1.ActivityKind_ACTIVITY_KIND_HIKING:      setlog.ActivityKindHiking,
		setlogv1.ActivityKind_ACTIVITY_KIND_CYCLING:     setlog.ActivityKindCycling,
		setlogv1.ActivityKind_ACTIVITY_KIND_YOGA:        setlog.ActivityKindYoga,
		setlogv1.ActivityKind_ACTIVITY_KIND_PILATES:     setlog.ActivityKindPilates,
		setlogv1.ActivityKind_ACTIVITY_KIND_STRETCHING:  setlog.ActivityKindStretching,
		setlogv1.ActivityKind_ACTIVITY_KIND_MEDITATION:  setlog.ActivityKindMeditation,
		setlogv1.ActivityKind_ACTIVITY_KIND_SWIMMING:    setlog.ActivityKindSwimming,
		setlogv1.ActivityKind_ACTIVITY_KIND_HIIT:        setlog.ActivityKindHIIT,
		setlogv1.ActivityKind_ACTIVITY_KIND_DANCE:       setlog.ActivityKindDance,
		setlogv1.ActivityKind_ACTIVITY_KIND_OTHER:       setlog.ActivityKindOther,
	}
	require.Len(t, activities, len(setlogv1.ActivityKind_name))
	for wire, want := range activities {
		got, err := DecodePayload(setlog.KindWorkout, marshal(t, &setlogv1.Workout{Id: "w-1", Activity: wire}))
		require.NoError(t, err)
		workout, ok := got.(setlog.Workout)
		require.True(t, ok, wire.String())
		require.Equal(t, want, workout.Activity, wire.String())
	}
}

func TestDecodePayloadRejects(t *testing.T) {
	_, err := DecodePayload(setlog.KindSet, []byte("\xff\xff\xff"))
	require.ErrorContains(t, err, "unmarshal set")

	_, err = DecodePayload(setlog.KindUnspecified, marshal(t, &setlogv1.Set{Id: "set-1"}))
	require.ErrorContains(t, err, "no payload message for kind unspecified")

	beyond := timestamppb.New(time.Date(3000, 1, 1, 0, 0, 0, 0, time.UTC))
	_, err = DecodePayload(setlog.KindWorkout, marshal(t, &setlogv1.Workout{Id: "w-1", StartedAt: beyond}))
	require.ErrorContains(t, err, "started_at 3000-01-01 00:00:00 +0000 UTC outside int64 nanosecond range")

	_, err = DecodePayload(setlog.KindWorkout, marshal(t, &setlogv1.Workout{Id: "w-1", FinishedAt: beyond}))
	require.ErrorContains(t, err, "finished_at 3000-01-01 00:00:00 +0000 UTC outside int64 nanosecond range")

	_, err = DecodePayload(setlog.KindSet, marshal(t, &setlogv1.Set{Id: "set-1", CompletedAt: beyond}))
	require.ErrorContains(t, err, "completed_at 3000-01-01 00:00:00 +0000 UTC outside int64 nanosecond range")
}

type unknownEntity struct{}

func (unknownEntity) EntityID() string {
	return "x-1"
}

func TestEncodePayloadRoundTrip(t *testing.T) {
	started := time.Date(2026, 9, 9, 18, 30, 0, 123456789, time.UTC)
	completed := started.Add(90 * time.Second)

	cases := []struct {
		kind   setlog.EntityKind
		entity setlog.Entity
	}{
		{setlog.KindExercise, setlog.Exercise{
			ID: "ex-1", Name: "squat", Kind: setlog.ExerciseKindDistanceDuration,
			DefaultRestSec: 180, WeightStepKg: 2.5, Notes: "low bar", Archived: true,
		}},
		{setlog.KindTemplate, setlog.Template{
			ID: "tpl-1", Name: "legs", Position: 2, Archived: true,
			Items: []setlog.TemplateItem{
				{ExerciseID: "ex-2", Position: 3, TargetSets: 4, TargetReps: 5, RestSec: 180, SupersetGroup: 6, Notes: "heavy"},
				{
					ExerciseID: "ex-1", Position: 7, TargetSets: 8, TargetReps: 9, RestSec: 90, SupersetGroup: 10,
					Sets: []setlog.TemplateSet{
						{Type: setlog.SetTypeWarmup, WeightKg: 42.5, Reps: 11, DurationSec: 40, DistanceM: 1200.5},
						{Type: setlog.SetTypeNormal},
					},
				},
			},
		}},
		{setlog.KindWorkout, setlog.Workout{
			ID: "w-1", Name: "legs day", TemplateID: "tpl-1", StartedAt: started, FinishedAt: completed,
			Notes: "heavy", HKWorkoutUUID: "hk-1", Activity: setlog.ActivityKindOther, DistanceM: 5012.5, Source: "Strava",
		}},
		{setlog.KindWorkout, setlog.Workout{ID: "w-2", Name: "no times"}},
		{setlog.KindWorkoutExercise, setlog.WorkoutExercise{
			ID: "we-1", WorkoutID: "w-1", ExerciseID: "ex-1", Position: 2, SupersetGroup: 3, Notes: "belt",
		}},
		{setlog.KindSet, setlog.Set{
			ID: "set-1", WorkoutExerciseID: "we-1", Position: 3, Type: setlog.SetTypeFailure,
			WeightKg: 102.5, Reps: 5, DurationSec: 40, DistanceM: 1200.5, RPE: 8.5, CompletedAt: completed,
		}},
		{setlog.KindSet, setlog.Set{ID: "set-2", WorkoutExerciseID: "we-1"}},
	}

	for _, tc := range cases {
		t.Run(tc.entity.EntityID(), func(t *testing.T) {
			payload, err := EncodePayload(tc.entity)
			require.NoError(t, err)

			got, err := DecodePayload(tc.kind, payload)

			require.NoError(t, err)
			require.Equal(t, tc.entity, got)
		})
	}

	_, err := EncodePayload(unknownEntity{})
	require.ErrorContains(t, err, "no payload message for entity service.unknownEntity")
}
