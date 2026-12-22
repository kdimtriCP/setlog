package service

import (
	"context"
	"errors"
	"fmt"

	kerrors "github.com/go-kratos/kratos/v3/errors"
	"github.com/google/uuid"
	"google.golang.org/protobuf/proto"
	"google.golang.org/protobuf/types/known/timestamppb"

	setlogv1 "github.com/kdimtricp/setlog/server/api/setlog/v1"
	"github.com/kdimtricp/setlog/server/internal/biz"
	"github.com/kdimtricp/setlog/server/internal/model/setlog"
)

type SyncService struct {
	setlogv1.UnimplementedSyncServiceServer
	sync *biz.Sync
}

func NewSyncService(sync *biz.Sync) *SyncService {
	return &SyncService{sync: sync}
}

func (s *SyncService) Push(ctx context.Context, req *setlogv1.PushRequest) (*setlogv1.PushResponse, error) {
	events := make([]setlog.Event, 0, len(req.GetEvents()))
	for _, e := range req.GetEvents() {
		event, err := eventFromProto(e)
		if err != nil {
			return nil, s.rejectPush(ctx, req, err)
		}
		events = append(events, event)
	}

	res, err := s.sync.Push(ctx, req.GetDeviceId(), events)
	if err != nil {
		return nil, s.rejectPush(ctx, req, err)
	}

	return &setlogv1.PushResponse{LastServerSeq: res.LastServerSeq}, nil
}

func (s *SyncService) rejectPush(ctx context.Context, req *setlogv1.PushRequest, cause error) error {
	err := transportError(cause)
	s.sync.CountRejected(ctx, req.GetDeviceId(), kerrors.Reason(err), len(req.GetEvents()))

	return err
}

func (s *SyncService) Pull(ctx context.Context, req *setlogv1.PullRequest) (*setlogv1.PullResponse, error) {
	page, err := s.sync.Pull(ctx, req.GetDeviceId(), req.GetAfterServerSeq(), int(req.GetLimit()))
	if err != nil {
		return nil, transportError(err)
	}

	resp := &setlogv1.PullResponse{
		Events:             make([]*setlogv1.Event, 0, len(page.Events)),
		NextAfterServerSeq: page.NextAfter,
		HasMore:            page.HasMore,
	}
	for _, e := range page.Events {
		event, err := eventToProto(e)
		if err != nil {
			return nil, transportError(err)
		}
		resp.Events = append(resp.Events, event)
	}

	return resp, nil
}

func eventFromProto(e *setlogv1.Event) (setlog.Event, error) {
	id := e.GetEventId()
	if _, err := uuid.Parse(id); err != nil {
		return setlog.Event{}, fmt.Errorf("%w: event %s: event_id: %w", biz.ErrInvalidEvent, id, err)
	}
	if _, ok := setlogv1.Op_name[int32(e.GetOp())]; !ok {
		return setlog.Event{}, fmt.Errorf("%w: event %s: op %d outside the contract",
			biz.ErrInvalidEvent, id, int32(e.GetOp()))
	}
	if _, ok := setlogv1.EntityKind_name[int32(e.GetKind())]; !ok {
		return setlog.Event{}, fmt.Errorf("%w: event %s: kind %d outside the contract",
			biz.ErrInvalidEvent, id, int32(e.GetKind()))
	}
	occurredAt, err := timeFromProto("occurred_at", e.GetOccurredAt())
	if err != nil {
		return setlog.Event{}, fmt.Errorf("%w: event %s: %w", biz.ErrInvalidEvent, id, err)
	}

	kind := setlog.EntityKind(e.GetKind())
	var payload []byte
	if payloadKind, msg := payloadOf(e); msg != nil {
		if payloadKind != kind {
			return setlog.Event{}, fmt.Errorf("%w: event %s: %s payload under kind %s",
				biz.ErrInvalidEvent, id, payloadKind, kind)
		}
		if e.GetOp() == setlogv1.Op_OP_DELETE {
			return setlog.Event{}, fmt.Errorf("%w: event %s: delete with payload", biz.ErrInvalidEvent, id)
		}
		if payload, err = proto.Marshal(msg); err != nil {
			return setlog.Event{}, fmt.Errorf("%w: event %s: marshal payload: %w", biz.ErrInvalidEvent, id, err)
		}
	}

	return setlog.Event{
		EventID:    id,
		DeviceID:   e.GetDeviceId(),
		DeviceSeq:  e.GetDeviceSeq(),
		OccurredAt: occurredAt,
		Op:         setlog.Op(e.GetOp()),
		Kind:       kind,
		EntityID:   e.GetEntityId(),
		Payload:    payload,
	}, nil
}

func eventToProto(e setlog.Event) (*setlogv1.Event, error) {
	out := &setlogv1.Event{
		EventId:    e.EventID,
		DeviceId:   e.DeviceID,
		DeviceSeq:  e.DeviceSeq,
		ServerSeq:  e.ServerSeq,
		OccurredAt: timestamppb.New(e.OccurredAt),
		Op:         setlogv1.Op(e.Op),
		Kind:       setlogv1.EntityKind(e.Kind),
		EntityId:   e.EntityID,
	}
	if e.Op != setlog.OpUpsert {
		return out, nil
	}

	var msg proto.Message
	switch e.Kind {
	case setlog.KindExercise:
		m := &setlogv1.Exercise{}
		out.Payload, msg = &setlogv1.Event_Exercise{Exercise: m}, m
	case setlog.KindTemplate:
		m := &setlogv1.Template{}
		out.Payload, msg = &setlogv1.Event_Template{Template: m}, m
	case setlog.KindWorkout:
		m := &setlogv1.Workout{}
		out.Payload, msg = &setlogv1.Event_Workout{Workout: m}, m
	case setlog.KindWorkoutExercise:
		m := &setlogv1.WorkoutExercise{}
		out.Payload, msg = &setlogv1.Event_WorkoutExercise{WorkoutExercise: m}, m
	case setlog.KindSet:
		m := &setlogv1.Set{}
		out.Payload, msg = &setlogv1.Event_Set{Set: m}, m
	default:
		return nil, fmt.Errorf("event %s: no payload message for kind %s", e.EventID, e.Kind)
	}
	if err := proto.Unmarshal(e.Payload, msg); err != nil {
		return nil, fmt.Errorf("event %s: unmarshal %s payload: %w", e.EventID, e.Kind, err)
	}

	return out, nil
}

func payloadOf(e *setlogv1.Event) (setlog.EntityKind, proto.Message) {
	switch p := e.GetPayload().(type) {
	case *setlogv1.Event_Exercise:
		return setlog.KindExercise, p.Exercise
	case *setlogv1.Event_Template:
		return setlog.KindTemplate, p.Template
	case *setlogv1.Event_Workout:
		return setlog.KindWorkout, p.Workout
	case *setlogv1.Event_WorkoutExercise:
		return setlog.KindWorkoutExercise, p.WorkoutExercise
	case *setlogv1.Event_Set:
		return setlog.KindSet, p.Set
	default:
		return setlog.KindUnspecified, nil
	}
}

func transportError(err error) error {
	switch {
	case errors.Is(err, biz.ErrInvalidEvent):
		return kerrors.BadRequest("INVALID_EVENT", err.Error())
	case errors.Is(err, biz.ErrLimitExceeded):
		return kerrors.BadRequest("LIMIT_EXCEEDED", err.Error())
	default:
		return kerrors.InternalServer("INTERNAL", "internal error").WithCause(err)
	}
}
