package biz

import (
	"context"
	"testing"
	"time"

	"github.com/stretchr/testify/require"

	"github.com/kdimtricp/setlog/server/internal/model/setlog"
)

type readCall struct {
	after int64
	limit int
}

type fakeStore struct {
	appends [][]setlog.Event
	reads   []readCall
	result  setlog.AppendResult
	events  []setlog.Event
	err     error
}

func (f *fakeStore) AppendEvents(_ context.Context, events []setlog.Event) (setlog.AppendResult, error) {
	f.appends = append(f.appends, events)

	return f.result, f.err
}

func (f *fakeStore) EventsAfter(_ context.Context, after int64, limit int) ([]setlog.Event, error) {
	f.reads = append(f.reads, readCall{after: after, limit: limit})

	return f.events, f.err
}

func validEvent() setlog.Event {
	return setlog.Event{
		EventID:    "e1",
		DeviceID:   "watch-1",
		DeviceSeq:  1,
		OccurredAt: time.Date(2026, 9, 9, 12, 0, 0, 0, time.UTC),
		Op:         setlog.OpUpsert,
		Kind:       setlog.KindSet,
		EntityID:   "set-1",
		Payload:    []byte("payload"),
	}
}

func TestAppendRejectsBatch(t *testing.T) {
	cases := []struct {
		name    string
		mutate  func(e *setlog.Event)
		wantMsg string
	}{
		{"empty event_id", func(e *setlog.Event) { e.EventID = "" }, "empty event_id"},
		{"empty entity_id", func(e *setlog.Event) { e.EntityID = "" }, "event e2: empty entity_id"},
		{"unspecified op", func(e *setlog.Event) { e.Op = setlog.OpUnspecified }, "event e2: unspecified op"},
		{"unspecified kind", func(e *setlog.Event) { e.Kind = setlog.KindUnspecified }, "event e2: unspecified kind"},
		{"zero occurred_at", func(e *setlog.Event) { e.OccurredAt = time.Time{} }, "event e2: zero occurred_at"},
		{"upsert without payload", func(e *setlog.Event) { e.Payload = nil }, "event e2: upsert without payload"},
		{"delete with payload", func(e *setlog.Event) { e.Op = setlog.OpDelete }, "event e2: delete with payload"},
	}

	for _, tc := range cases {
		t.Run(tc.name, func(t *testing.T) {
			bad := validEvent()
			bad.EventID = "e2"
			tc.mutate(&bad)
			store := &fakeStore{}

			_, err := NewEventLog(store).Append(context.Background(), []setlog.Event{validEvent(), bad})

			require.ErrorIs(t, err, ErrInvalidEvent)
			require.ErrorContains(t, err, tc.wantMsg)
			require.Empty(t, store.appends)
		})
	}
}

func TestAppendPassesValidBatchThrough(t *testing.T) {
	store := &fakeStore{result: setlog.AppendResult{LastServerSeq: 42, Inserted: 2}}
	second := validEvent()
	second.EventID = "e2"
	batch := []setlog.Event{validEvent(), second}

	res, err := NewEventLog(store).Append(context.Background(), batch)

	require.NoError(t, err)
	require.Equal(t, setlog.AppendResult{LastServerSeq: 42, Inserted: 2}, res)
	require.Len(t, store.appends, 1)
	require.Equal(t, batch, store.appends[0])
}

func TestAppendEmptyBatchStillAsksTheStore(t *testing.T) {
	store := &fakeStore{result: setlog.AppendResult{LastServerSeq: 7}}

	res, err := NewEventLog(store).Append(context.Background(), nil)

	require.NoError(t, err)
	require.Equal(t, int64(7), res.LastServerSeq)
	require.Len(t, store.appends, 1)
}
