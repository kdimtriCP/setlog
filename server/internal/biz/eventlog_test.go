package biz

import (
	"context"
	"errors"
	"fmt"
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

type fakeDecoder struct {
	calls int
}

func (d *fakeDecoder) decode(_ setlog.EntityKind, payload []byte) (setlog.Entity, error) {
	d.calls++

	switch string(payload) {
	case "garbage":
		return nil, errors.New("cannot parse")
	case "set-2":
		return setlog.Set{ID: "set-2"}, nil
	}

	return setlog.Set{ID: "set-1"}, nil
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
		{
			"occurred_at outside int64 nanosecond range",
			func(e *setlog.Event) { e.OccurredAt = time.Date(3000, 1, 1, 0, 0, 0, 0, time.UTC) },
			"event e2: occurred_at outside int64 nanosecond range",
		},
		{"upsert without payload", func(e *setlog.Event) { e.Payload = nil }, "event e2: upsert without payload"},
		{"delete with payload", func(e *setlog.Event) { e.Op = setlog.OpDelete }, "event e2: delete with payload"},
		{"payload does not decode", func(e *setlog.Event) { e.Payload = []byte("garbage") }, "event e2: cannot parse"},
		{
			"payload id is not entity_id", func(e *setlog.Event) { e.Payload = []byte("set-2") },
			"event e2: payload id set-2 is not entity_id set-1",
		},
	}

	for _, tc := range cases {
		t.Run(tc.name, func(t *testing.T) {
			bad := validEvent()
			bad.EventID = "e2"
			tc.mutate(&bad)
			store := &fakeStore{}

			_, err := NewEventLog(store, (&fakeDecoder{}).decode).
				Append(context.Background(), []setlog.Event{validEvent(), bad})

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

	res, err := NewEventLog(store, (&fakeDecoder{}).decode).Append(context.Background(), batch)

	require.NoError(t, err)
	require.Equal(t, setlog.AppendResult{LastServerSeq: 42, Inserted: 2}, res)
	require.Len(t, store.appends, 1)
	want := []setlog.Event{validEvent(), second}
	want[0].Entity = setlog.Set{ID: "set-1"}
	want[1].Entity = setlog.Set{ID: "set-1"}
	require.Equal(t, want, store.appends[0])
}

func TestAppendAttachesEntity(t *testing.T) {
	store := &fakeStore{}
	decoder := &fakeDecoder{}
	deleted := validEvent()
	deleted.EventID = "e2"
	deleted.Op = setlog.OpDelete
	deleted.Payload = nil
	batch := []setlog.Event{validEvent(), deleted}

	_, err := NewEventLog(store, decoder.decode).Append(context.Background(), batch)

	require.NoError(t, err)
	require.Equal(t, 1, decoder.calls)
	require.Len(t, store.appends, 1)
	require.Equal(t, setlog.Set{ID: "set-1"}, store.appends[0][0].Entity)
	require.Nil(t, store.appends[0][1].Entity)
	require.Nil(t, batch[0].Entity)
}

func TestAppendEmptyBatchStillAsksTheStore(t *testing.T) {
	store := &fakeStore{result: setlog.AppendResult{LastServerSeq: 7}}

	res, err := NewEventLog(store, (&fakeDecoder{}).decode).Append(context.Background(), nil)

	require.NoError(t, err)
	require.Equal(t, int64(7), res.LastServerSeq)
	require.Len(t, store.appends, 1)
}

func TestAppendRejectsOverLimit(t *testing.T) {
	batch := make([]setlog.Event, 0, maxAppendBatch+1)
	for i := range maxAppendBatch + 1 {
		e := validEvent()
		e.EventID = fmt.Sprintf("e%d", i)
		batch = append(batch, e)
	}
	store := &fakeStore{}
	decoder := &fakeDecoder{}

	_, err := NewEventLog(store, decoder.decode).Append(context.Background(), batch)

	require.ErrorIs(t, err, ErrLimitExceeded)
	require.ErrorContains(t, err, "1001 events, at most 1000")
	require.Empty(t, store.appends)
	require.Zero(t, decoder.calls)

	_, err = NewEventLog(store, decoder.decode).Append(context.Background(), batch[:maxAppendBatch])

	require.NoError(t, err)
	require.Len(t, store.appends, 1)
	require.Len(t, store.appends[0], maxAppendBatch)
}

func pageOf(seqs ...int64) []setlog.Event {
	events := make([]setlog.Event, 0, len(seqs))
	for _, seq := range seqs {
		e := validEvent()
		e.EventID = fmt.Sprintf("e%d", seq)
		e.ServerSeq = seq
		events = append(events, e)
	}

	return events
}

func TestReadClampsLimit(t *testing.T) {
	cases := []struct {
		name  string
		limit int
		want  int
	}{
		{"zero becomes the default", 0, defaultReadLimit + 1},
		{"negative becomes the default", -5, defaultReadLimit + 1},
		{"in range keeps the probe", 10, 11},
	}

	for _, tc := range cases {
		t.Run(tc.name, func(t *testing.T) {
			store := &fakeStore{}

			_, err := NewEventLog(store, nil).Read(context.Background(), 3, tc.limit)

			require.NoError(t, err)
			require.Equal(t, []readCall{{after: 3, limit: tc.want}}, store.reads)
		})
	}
}

func TestReadRejectsOverLimit(t *testing.T) {
	store := &fakeStore{}

	_, err := NewEventLog(store, nil).Read(context.Background(), 3, maxReadLimit+1)

	require.ErrorIs(t, err, ErrLimitExceeded)
	require.ErrorContains(t, err, "limit 1001, at most 1000")
	require.Empty(t, store.reads)

	_, err = NewEventLog(store, nil).Read(context.Background(), 3, maxReadLimit)

	require.NoError(t, err)
	require.Equal(t, []readCall{{after: 3, limit: maxReadLimit + 1}}, store.reads)
}

func TestReadHasMore(t *testing.T) {
	store := &fakeStore{events: pageOf(1, 2, 3)}

	page, err := NewEventLog(store, nil).Read(context.Background(), 0, 2)

	require.NoError(t, err)
	require.True(t, page.HasMore)
	require.Len(t, page.Events, 2)
	require.Equal(t, int64(2), page.NextAfter)
}

func TestReadTail(t *testing.T) {
	store := &fakeStore{events: pageOf(5, 6)}

	page, err := NewEventLog(store, nil).Read(context.Background(), 4, 10)

	require.NoError(t, err)
	require.False(t, page.HasMore)
	require.Len(t, page.Events, 2)
	require.Equal(t, int64(6), page.NextAfter)
}

func TestReadEmptyKeepsCursor(t *testing.T) {
	store := &fakeStore{}

	page, err := NewEventLog(store, nil).Read(context.Background(), 41, 10)

	require.NoError(t, err)
	require.False(t, page.HasMore)
	require.Empty(t, page.Events)
	require.Equal(t, int64(41), page.NextAfter)
}

func TestReadPropagatesStoreError(t *testing.T) {
	store := &fakeStore{err: errors.New("disk gone")}

	_, err := NewEventLog(store, nil).Read(context.Background(), 0, 10)

	require.ErrorContains(t, err, "disk gone")
}
