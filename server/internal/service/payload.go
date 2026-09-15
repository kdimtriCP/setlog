package service

import (
	"fmt"
	"time"

	"google.golang.org/protobuf/proto"
	"google.golang.org/protobuf/types/known/timestamppb"

	setlogv1 "github.com/kdimtricp/setlog/server/api/setlog/v1"
	"github.com/kdimtricp/setlog/server/internal/model/setlog"
)

func DecodePayload(kind setlog.EntityKind, payload []byte) (setlog.Entity, error) {
	switch kind {
	case setlog.KindExercise:
		m := &setlogv1.Exercise{}
		if err := proto.Unmarshal(payload, m); err != nil {
			return nil, fmt.Errorf("unmarshal exercise: %w", err)
		}
		return exerciseFromProto(m), nil
	case setlog.KindTemplate:
		m := &setlogv1.Template{}
		if err := proto.Unmarshal(payload, m); err != nil {
			return nil, fmt.Errorf("unmarshal template: %w", err)
		}
		return templateFromProto(m), nil
	case setlog.KindWorkout:
		m := &setlogv1.Workout{}
		if err := proto.Unmarshal(payload, m); err != nil {
			return nil, fmt.Errorf("unmarshal workout: %w", err)
		}
		return workoutFromProto(m), nil
	case setlog.KindWorkoutExercise:
		m := &setlogv1.WorkoutExercise{}
		if err := proto.Unmarshal(payload, m); err != nil {
			return nil, fmt.Errorf("unmarshal workout_exercise: %w", err)
		}
		return workoutExerciseFromProto(m), nil
	case setlog.KindSet:
		m := &setlogv1.Set{}
		if err := proto.Unmarshal(payload, m); err != nil {
			return nil, fmt.Errorf("unmarshal set: %w", err)
		}
		return setFromProto(m), nil
	default:
		return nil, fmt.Errorf("no payload message for kind %s", kind)
	}
}

func exerciseFromProto(m *setlogv1.Exercise) setlog.Exercise {
	return setlog.Exercise{
		ID:             m.GetId(),
		Name:           m.GetName(),
		Kind:           setlog.ExerciseKind(m.GetKind()),
		DefaultRestSec: m.GetDefaultRestSec(),
		WeightStepKg:   m.GetWeightStepKg(),
		Notes:          m.GetNotes(),
		Archived:       m.GetArchived(),
	}
}

func templateFromProto(m *setlogv1.Template) setlog.Template {
	var items []setlog.TemplateItem
	for _, item := range m.GetItems() {
		items = append(items, setlog.TemplateItem{
			ExerciseID:    item.GetExerciseId(),
			Position:      item.GetPosition(),
			TargetSets:    item.GetTargetSets(),
			TargetReps:    item.GetTargetReps(),
			RestSec:       item.GetRestSec(),
			SupersetGroup: item.GetSupersetGroup(),
			Notes:         item.GetNotes(),
		})
	}

	return setlog.Template{
		ID:       m.GetId(),
		Name:     m.GetName(),
		Position: m.GetPosition(),
		Items:    items,
		Archived: m.GetArchived(),
	}
}

func workoutFromProto(m *setlogv1.Workout) setlog.Workout {
	return setlog.Workout{
		ID:            m.GetId(),
		Name:          m.GetName(),
		TemplateID:    m.GetTemplateId(),
		StartedAt:     timeFromProto(m.GetStartedAt()),
		FinishedAt:    timeFromProto(m.GetFinishedAt()),
		Notes:         m.GetNotes(),
		HKWorkoutUUID: m.GetHkWorkoutUuid(),
	}
}

func workoutExerciseFromProto(m *setlogv1.WorkoutExercise) setlog.WorkoutExercise {
	return setlog.WorkoutExercise{
		ID:            m.GetId(),
		WorkoutID:     m.GetWorkoutId(),
		ExerciseID:    m.GetExerciseId(),
		Position:      m.GetPosition(),
		SupersetGroup: m.GetSupersetGroup(),
		Notes:         m.GetNotes(),
	}
}

func setFromProto(m *setlogv1.Set) setlog.Set {
	return setlog.Set{
		ID:                m.GetId(),
		WorkoutExerciseID: m.GetWorkoutExerciseId(),
		Position:          m.GetPosition(),
		Type:              setlog.SetType(m.GetType()),
		WeightKg:          m.GetWeightKg(),
		Reps:              m.GetReps(),
		DurationSec:       m.GetDurationSec(),
		DistanceM:         m.GetDistanceM(),
		RPE:               m.GetRpe(),
		CompletedAt:       timeFromProto(m.GetCompletedAt()),
	}
}

func timeFromProto(ts *timestamppb.Timestamp) time.Time {
	if ts == nil {
		return time.Time{}
	}

	return ts.AsTime()
}
