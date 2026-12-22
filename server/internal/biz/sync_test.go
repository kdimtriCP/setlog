package biz

import (
	"context"
	"errors"
	"testing"
	"time"

	"github.com/stretchr/testify/require"

	"github.com/kdimtricp/setlog/server/internal/model/setlog"
)

type cursorCall struct {
	deviceID string
	seq      int64
}

type fakeCursors struct {
	calls []cursorCall
	err   error
}

func (f *fakeCursors) RecordCursor(_ context.Context, deviceID string, seq int64, _ time.Time) error {
	f.calls = append(f.calls, cursorCall{deviceID: deviceID, seq: seq})

	return f.err
}

func newSync(store *fakeStore, cursors *fakeCursors) *Sync {
	return NewSync(NewEventLog(store, nil), cursors, &fakeSyncStats{})
}

func TestPullRecordsCursor(t *testing.T) {
	cursors := &fakeCursors{}

	page, err := newSync(&fakeStore{events: pageOf(4, 5, 6)}, cursors).Pull(context.Background(), "phone-1", 3, 2)

	require.NoError(t, err)
	require.Equal(t, int64(5), page.NextAfter)
	require.Equal(t, []cursorCall{{deviceID: "phone-1", seq: 5}}, cursors.calls)
}

func TestPullEmptyPageRecordsAfter(t *testing.T) {
	cursors := &fakeCursors{}

	page, err := newSync(&fakeStore{}, cursors).Pull(context.Background(), "phone-1", 41, 10)

	require.NoError(t, err)
	require.Empty(t, page.Events)
	require.Equal(t, []cursorCall{{deviceID: "phone-1", seq: 41}}, cursors.calls)
}

func TestPullWithoutDeviceSkipsCursor(t *testing.T) {
	cursors := &fakeCursors{}

	page, err := newSync(&fakeStore{events: pageOf(1)}, cursors).Pull(context.Background(), "", 0, 10)

	require.NoError(t, err)
	require.Len(t, page.Events, 1)
	require.Empty(t, cursors.calls)
}

func TestPullCursorErrorFailsPull(t *testing.T) {
	cursors := &fakeCursors{err: errors.New("database is locked")}

	page, err := newSync(&fakeStore{events: pageOf(1)}, cursors).Pull(context.Background(), "phone-1", 0, 10)

	require.ErrorContains(t, err, "database is locked")
	require.Equal(t, setlog.Page{}, page)
	require.Len(t, cursors.calls, 1)
}

func TestPullReadErrorSkipsCursor(t *testing.T) {
	cursors := &fakeCursors{}

	_, err := newSync(&fakeStore{err: errors.New("disk gone")}, cursors).Pull(context.Background(), "phone-1", 0, 10)

	require.ErrorContains(t, err, "disk gone")
	require.Empty(t, cursors.calls)
}
