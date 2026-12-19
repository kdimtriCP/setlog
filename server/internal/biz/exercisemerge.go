package biz

import (
	"context"
	"errors"
	"fmt"
	"time"

	"github.com/google/uuid"

	"github.com/kdimtricp/setlog/server/internal/model/setlog"
)

var ErrNoExercise = errors.New("no such exercise")

type MergeStore interface {
	Exercises(ctx context.Context) ([]setlog.Exercise, error)
	WorkoutExercisesOf(ctx context.Context, exerciseID string) ([]setlog.WorkoutExercise, error)
	LastDeviceSeq(ctx context.Context, deviceID string) (int64, error)
}

type ExerciseMerge struct {
	log      *EventLog
	store    MergeStore
	encode   PayloadEncoder
	deviceID string
}

func NewExerciseMerge(log *EventLog, store MergeStore, encode PayloadEncoder, deviceID string) *ExerciseMerge {
	return &ExerciseMerge{log: log, store: store, encode: encode, deviceID: deviceID}
}

func (m *ExerciseMerge) Merge(ctx context.Context, fromID, intoID string) (setlog.MergeReport, error) {
	if fromID == intoID {
		return setlog.MergeReport{}, fmt.Errorf("merge %s into itself", fromID)
	}
	from, into, err := m.pair(ctx, fromID, intoID)
	if err != nil {
		return setlog.MergeReport{}, err
	}
	wes, err := m.store.WorkoutExercisesOf(ctx, fromID)
	if err != nil {
		return setlog.MergeReport{}, err
	}

	var events []setlog.Event
	for _, we := range wes {
		we.ExerciseID = intoID
		events = append(events, setlog.Event{Kind: setlog.KindWorkoutExercise, EntityID: we.ID, Entity: we})
	}
	report := setlog.MergeReport{From: from, Into: into, WorkoutExercises: len(wes), Archived: !from.Archived}
	if report.Archived {
		from.Archived = true
		events = append(events, setlog.Event{Kind: setlog.KindExercise, EntityID: from.ID, Entity: from})
	}
	if len(events) == 0 {
		return report, nil
	}

	if err := m.stamp(ctx, events); err != nil {
		return setlog.MergeReport{}, err
	}
	res, err := m.log.Append(ctx, events)
	if err != nil {
		return setlog.MergeReport{}, err
	}
	report.Events, report.Inserted = len(events), res.Inserted

	return report, nil
}

func (m *ExerciseMerge) pair(ctx context.Context, fromID, intoID string) (setlog.Exercise, setlog.Exercise, error) {
	exercises, err := m.store.Exercises(ctx)
	if err != nil {
		return setlog.Exercise{}, setlog.Exercise{}, err
	}

	byID := make(map[string]setlog.Exercise, len(exercises))
	for _, x := range exercises {
		byID[x.ID] = x
	}
	for _, id := range []string{fromID, intoID} {
		if _, ok := byID[id]; !ok {
			return setlog.Exercise{}, setlog.Exercise{}, fmt.Errorf("%w: %s", ErrNoExercise, id)
		}
	}

	return byID[fromID], byID[intoID], nil
}

func (m *ExerciseMerge) stamp(ctx context.Context, events []setlog.Event) error {
	seq, err := m.store.LastDeviceSeq(ctx, m.deviceID)
	if err != nil {
		return err
	}

	now := time.Now().UTC()
	for i := range events {
		e := &events[i]
		payload, err := m.encode(e.Entity)
		if err != nil {
			return fmt.Errorf("encode %s %s: %w", e.Kind, e.EntityID, err)
		}
		e.EventID = uuid.NewString()
		e.DeviceID = m.deviceID
		e.DeviceSeq = seq + int64(i) + 1
		e.OccurredAt = now
		e.Op = setlog.OpUpsert
		e.Payload = payload
	}

	return nil
}
