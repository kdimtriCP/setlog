package service

import (
	"errors"
	"fmt"
	"testing"
	"time"

	kerrors "github.com/go-kratos/kratos/v3/errors"
	"github.com/stretchr/testify/require"
	"google.golang.org/protobuf/encoding/protowire"
	"google.golang.org/protobuf/proto"
	"google.golang.org/protobuf/types/known/timestamppb"

	setlogv1 "github.com/kdimtricp/setlog/server/api/setlog/v1"
	"github.com/kdimtricp/setlog/server/internal/biz"
	"github.com/kdimtricp/setlog/server/internal/model/setlog"
)

const eventID = "6f1c2b52-8d7e-4f0a-9c3b-2a1d5e4f6a70"

func header(op setlogv1.Op, kind setlogv1.EntityKind, entityID string) *setlogv1.Event {
	return &setlogv1.Event{
		EventId:    eventID,
		DeviceId:   "phone-1",
		DeviceSeq:  1,
		OccurredAt: timestamppb.New(time.Date(2026, 9, 15, 10, 0, 0, 123456789, time.UTC)),
		Op:         op,
		Kind:       kind,
		EntityId:   entityID,
	}
}

func exerciseEvent() *setlogv1.Event {
	e := header(setlogv1.Op_OP_UPSERT, setlogv1.EntityKind_ENTITY_KIND_EXERCISE, "ex-1")
	e.Payload = &setlogv1.Event_Exercise{Exercise: &setlogv1.Exercise{Id: "ex-1", Name: "squat"}}

	return e
}

func TestEventFromProtoRejects(t *testing.T) {
	cases := []struct {
		name    string
		mutate  func(e *setlogv1.Event)
		wantMsg string
	}{
		{"event_id is not a UUID", func(e *setlogv1.Event) { e.EventId = "e1" }, "event e1: event_id: invalid UUID length: 2"},
		{"empty event_id", func(e *setlogv1.Event) { e.EventId = "" }, "event_id: invalid UUID length: 0"},
		{"kind 7", func(e *setlogv1.Event) { e.Kind = 7 }, "event " + eventID + ": kind 7 outside the contract"},
		{"kind 257 would truncate to exercise", func(e *setlogv1.Event) { e.Kind = 257 }, "kind 257 outside the contract"},
		{"op 3", func(e *setlogv1.Event) { e.Op = 3 }, "event " + eventID + ": op 3 outside the contract"},
		{
			"set payload under kind exercise",
			func(e *setlogv1.Event) { e.Payload = &setlogv1.Event_Set{Set: &setlogv1.Set{Id: "ex-1"}} },
			"event " + eventID + ": set payload under kind exercise",
		},
		{
			"delete with an empty payload",
			func(e *setlogv1.Event) {
				e.Op = setlogv1.Op_OP_DELETE
				e.Payload = &setlogv1.Event_Exercise{Exercise: &setlogv1.Exercise{}}
			},
			"event " + eventID + ": delete with payload",
		},
	}

	for _, tc := range cases {
		t.Run(tc.name, func(t *testing.T) {
			e := exerciseEvent()
			tc.mutate(e)

			_, err := eventFromProto(e)

			require.ErrorIs(t, err, biz.ErrInvalidEvent)
			require.ErrorContains(t, err, tc.wantMsg)
		})
	}
}

func TestEventFromProtoNilOccurredAt(t *testing.T) {
	e := exerciseEvent()
	e.OccurredAt = nil

	got, err := eventFromProto(e)

	require.NoError(t, err)
	require.True(t, got.OccurredAt.IsZero())
}

func TestEventRoundTrip(t *testing.T) {
	unknown := protowire.AppendString(protowire.AppendTag(nil, 99, protowire.BytesType), "from a newer client")
	exercise := exerciseEvent()
	exercise.GetExercise().ProtoReflect().SetUnknown(unknown)

	template := header(setlogv1.Op_OP_UPSERT, setlogv1.EntityKind_ENTITY_KIND_TEMPLATE, "tpl-1")
	template.Payload = &setlogv1.Event_Template{Template: &setlogv1.Template{
		Id: "tpl-1", Name: "legs", Items: []*setlogv1.TemplateItem{{ExerciseId: "ex-2"}, {ExerciseId: "ex-1"}},
	}}
	finished := timestamppb.New(time.Date(2026, 9, 15, 11, 0, 0, 5, time.UTC))
	workout := header(setlogv1.Op_OP_UPSERT, setlogv1.EntityKind_ENTITY_KIND_WORKOUT, "w-1")
	workout.Payload = &setlogv1.Event_Workout{Workout: &setlogv1.Workout{Id: "w-1", FinishedAt: finished}}
	workoutExercise := header(setlogv1.Op_OP_UPSERT, setlogv1.EntityKind_ENTITY_KIND_WORKOUT_EXERCISE, "we-1")
	workoutExercise.Payload = &setlogv1.Event_WorkoutExercise{WorkoutExercise: &setlogv1.WorkoutExercise{
		Id: "we-1", WorkoutId: "w-1", ExerciseId: "ex-1",
	}}
	set := header(setlogv1.Op_OP_UPSERT, setlogv1.EntityKind_ENTITY_KIND_SET, "set-1")
	set.Payload = &setlogv1.Event_Set{Set: &setlogv1.Set{Id: "set-1", Reps: 5, CompletedAt: finished}}
	deleted := header(setlogv1.Op_OP_DELETE, setlogv1.EntityKind_ENTITY_KIND_SET, "set-1")
	deleted.ServerSeq = 99

	cases := []struct {
		name  string
		event *setlogv1.Event
	}{
		{"exercise keeps an unknown field", exercise},
		{"template", template},
		{"workout", workout},
		{"workout exercise", workoutExercise},
		{"set", set},
		{"delete ignores the client's server_seq", deleted},
	}

	for _, tc := range cases {
		t.Run(tc.name, func(t *testing.T) {
			e, err := eventFromProto(tc.event)
			require.NoError(t, err)
			require.Zero(t, e.ServerSeq)
			e.ServerSeq = 7

			got, err := eventToProto(e)
			require.NoError(t, err)

			want := proto.CloneOf(tc.event)
			want.ServerSeq = 7
			require.True(t, proto.Equal(want, got), "want %v\ngot  %v", want, got)
		})
	}

	got, err := eventFromProto(exercise)
	require.NoError(t, err)
	back, err := eventToProto(got)
	require.NoError(t, err)
	require.Equal(t, []byte(unknown), []byte(back.GetExercise().ProtoReflect().GetUnknown()))
}

func TestEventEnumsMatchContract(t *testing.T) {
	ops := map[setlogv1.Op]setlog.Op{
		setlogv1.Op_OP_UNSPECIFIED: setlog.OpUnspecified,
		setlogv1.Op_OP_UPSERT:      setlog.OpUpsert,
		setlogv1.Op_OP_DELETE:      setlog.OpDelete,
	}
	require.Len(t, ops, len(setlogv1.Op_name))
	for wire, want := range ops {
		require.Equal(t, want, setlog.Op(wire), wire.String())
	}

	kinds := map[setlogv1.EntityKind]setlog.EntityKind{
		setlogv1.EntityKind_ENTITY_KIND_UNSPECIFIED:      setlog.KindUnspecified,
		setlogv1.EntityKind_ENTITY_KIND_EXERCISE:         setlog.KindExercise,
		setlogv1.EntityKind_ENTITY_KIND_TEMPLATE:         setlog.KindTemplate,
		setlogv1.EntityKind_ENTITY_KIND_WORKOUT:          setlog.KindWorkout,
		setlogv1.EntityKind_ENTITY_KIND_WORKOUT_EXERCISE: setlog.KindWorkoutExercise,
		setlogv1.EntityKind_ENTITY_KIND_SET:              setlog.KindSet,
	}
	require.Len(t, kinds, len(setlogv1.EntityKind_name))
	for wire, want := range kinds {
		require.Equal(t, want, setlog.EntityKind(wire), wire.String())
	}
}

func TestTransportError(t *testing.T) {
	cases := []struct {
		name       string
		err        error
		wantCode   int32
		wantReason string
		wantMsg    string
	}{
		{
			"invalid event", fmt.Errorf("%w: event e1: unspecified kind", biz.ErrInvalidEvent),
			400, "INVALID_EVENT", "invalid event: event e1: unspecified kind",
		},
		{
			"limit exceeded", fmt.Errorf("%w: limit 1001, at most 1000", biz.ErrLimitExceeded),
			400, "LIMIT_EXCEEDED", "limit exceeded: limit 1001, at most 1000",
		},
		{
			"anything else hides its text", errors.New("insert event e1: SQL logic error"),
			500, "INTERNAL", "internal error",
		},
	}

	for _, tc := range cases {
		t.Run(tc.name, func(t *testing.T) {
			se := kerrors.FromError(transportError(tc.err))

			require.Equal(t, tc.wantCode, se.Code)
			require.Equal(t, tc.wantReason, se.Reason)
			require.Equal(t, tc.wantMsg, se.Message)
		})
	}

	cause := errors.New("insert event e1: SQL logic error")
	require.ErrorIs(t, transportError(cause), cause)
}
