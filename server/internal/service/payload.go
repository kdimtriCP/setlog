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
		return workoutFromProto(m)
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
		return setFromProto(m)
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
		var sets []setlog.TemplateSet
		for _, set := range item.GetSets() {
			sets = append(sets, setlog.TemplateSet{
				Type:        setlog.SetType(set.GetType()),
				WeightKg:    set.GetWeightKg(),
				Reps:        set.GetReps(),
				DurationSec: set.GetDurationSec(),
				DistanceM:   set.GetDistanceM(),
			})
		}
		items = append(items, setlog.TemplateItem{
			ExerciseID:    item.GetExerciseId(),
			Position:      item.GetPosition(),
			TargetSets:    item.GetTargetSets(),
			TargetReps:    item.GetTargetReps(),
			RestSec:       item.GetRestSec(),
			SupersetGroup: item.GetSupersetGroup(),
			Notes:         item.GetNotes(),
			Sets:          sets,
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

func workoutFromProto(m *setlogv1.Workout) (setlog.Workout, error) {
	started, err := timeFromProto("started_at", m.GetStartedAt())
	if err != nil {
		return setlog.Workout{}, err
	}
	finished, err := timeFromProto("finished_at", m.GetFinishedAt())
	if err != nil {
		return setlog.Workout{}, err
	}

	return setlog.Workout{
		ID:            m.GetId(),
		Name:          m.GetName(),
		TemplateID:    m.GetTemplateId(),
		StartedAt:     started,
		FinishedAt:    finished,
		Notes:         m.GetNotes(),
		HKWorkoutUUID: m.GetHkWorkoutUuid(),
		Activity:      setlog.ActivityKind(m.GetActivity()),
		DistanceM:     m.GetDistanceM(),
		Source:        m.GetSource(),
	}, nil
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

func setFromProto(m *setlogv1.Set) (setlog.Set, error) {
	completed, err := timeFromProto("completed_at", m.GetCompletedAt())
	if err != nil {
		return setlog.Set{}, err
	}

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
		CompletedAt:       completed,
	}, nil
}

func timeFromProto(field string, ts *timestamppb.Timestamp) (time.Time, error) {
	if ts == nil {
		return time.Time{}, nil
	}
	t := ts.AsTime()
	if !time.Unix(0, t.UnixNano()).Equal(t) {
		return time.Time{}, fmt.Errorf("%s %s outside int64 nanosecond range", field, t)
	}

	return t, nil
}

func EncodePayload(entity setlog.Entity) ([]byte, error) {
	var m proto.Message
	switch e := entity.(type) {
	case setlog.Exercise:
		m = exerciseToProto(e)
	case setlog.Template:
		m = templateToProto(e)
	case setlog.Workout:
		m = workoutToProto(e)
	case setlog.WorkoutExercise:
		m = workoutExerciseToProto(e)
	case setlog.Set:
		m = setToProto(e)
	default:
		return nil, fmt.Errorf("no payload message for entity %T", entity)
	}

	payload, err := proto.Marshal(m)
	if err != nil {
		return nil, fmt.Errorf("marshal %T: %w", entity, err)
	}

	return payload, nil
}

func exerciseToProto(x setlog.Exercise) *setlogv1.Exercise {
	return &setlogv1.Exercise{
		Id:             x.ID,
		Name:           x.Name,
		Kind:           setlogv1.ExerciseKind(x.Kind),
		DefaultRestSec: x.DefaultRestSec,
		WeightStepKg:   x.WeightStepKg,
		Notes:          x.Notes,
		Archived:       x.Archived,
	}
}

func templateToProto(t setlog.Template) *setlogv1.Template {
	items := make([]*setlogv1.TemplateItem, 0, len(t.Items))
	for _, item := range t.Items {
		sets := make([]*setlogv1.TemplateSet, 0, len(item.Sets))
		for _, set := range item.Sets {
			sets = append(sets, &setlogv1.TemplateSet{
				Type:        setlogv1.SetType(set.Type),
				WeightKg:    set.WeightKg,
				Reps:        set.Reps,
				DurationSec: set.DurationSec,
				DistanceM:   set.DistanceM,
			})
		}
		items = append(items, &setlogv1.TemplateItem{
			ExerciseId:    item.ExerciseID,
			Position:      item.Position,
			TargetSets:    item.TargetSets,
			TargetReps:    item.TargetReps,
			RestSec:       item.RestSec,
			SupersetGroup: item.SupersetGroup,
			Notes:         item.Notes,
			Sets:          sets,
		})
	}

	return &setlogv1.Template{
		Id:       t.ID,
		Name:     t.Name,
		Position: t.Position,
		Items:    items,
		Archived: t.Archived,
	}
}

func workoutToProto(w setlog.Workout) *setlogv1.Workout {
	return &setlogv1.Workout{
		Id:            w.ID,
		Name:          w.Name,
		TemplateId:    w.TemplateID,
		StartedAt:     timeToProto(w.StartedAt),
		FinishedAt:    timeToProto(w.FinishedAt),
		Notes:         w.Notes,
		HkWorkoutUuid: w.HKWorkoutUUID,
		Activity:      setlogv1.ActivityKind(w.Activity),
		DistanceM:     w.DistanceM,
		Source:        w.Source,
	}
}

func workoutExerciseToProto(x setlog.WorkoutExercise) *setlogv1.WorkoutExercise {
	return &setlogv1.WorkoutExercise{
		Id:            x.ID,
		WorkoutId:     x.WorkoutID,
		ExerciseId:    x.ExerciseID,
		Position:      x.Position,
		SupersetGroup: x.SupersetGroup,
		Notes:         x.Notes,
	}
}

func setToProto(s setlog.Set) *setlogv1.Set {
	return &setlogv1.Set{
		Id:                s.ID,
		WorkoutExerciseId: s.WorkoutExerciseID,
		Position:          s.Position,
		Type:              setlogv1.SetType(s.Type),
		WeightKg:          s.WeightKg,
		Reps:              s.Reps,
		DurationSec:       s.DurationSec,
		DistanceM:         s.DistanceM,
		Rpe:               s.RPE,
		CompletedAt:       timeToProto(s.CompletedAt),
	}
}

func timeToProto(t time.Time) *timestamppb.Timestamp {
	if t.IsZero() {
		return nil
	}

	return timestamppb.New(t)
}
