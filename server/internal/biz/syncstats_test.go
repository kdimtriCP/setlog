package biz

import (
	"context"
	"errors"
	"testing"
	"time"

	"github.com/stretchr/testify/require"

	"github.com/kdimtricp/setlog/server/internal/model/setlog"
)

type fakeSyncStats struct {
	calls []setlog.SyncCounts
	err   error
}

func (f *fakeSyncStats) AddCounts(_ context.Context, _ string, counts setlog.SyncCounts, _ time.Time) error {
	f.calls = append(f.calls, counts)

	return f.err
}

func TestCountErrorDoesNotFailSync(t *testing.T) {
	stats := &fakeSyncStats{err: errors.New("database is locked")}
	sync := NewSync(NewEventLog(&fakeStore{events: pageOf(1)}, nil), &fakeCursors{}, stats)

	_, err := sync.Push(context.Background(), "phone-1", nil)
	require.NoError(t, err)
	page, err := sync.Pull(context.Background(), "phone-1", 0, 10)
	require.NoError(t, err)

	require.Len(t, page.Events, 1)
	require.Equal(t, []setlog.SyncCounts{{Pushes: 1}, {Pulls: 1}}, stats.calls)
}

func TestFailedPullIsNotCounted(t *testing.T) {
	stats := &fakeSyncStats{}
	cursors := &fakeCursors{err: errors.New("database is locked")}
	sync := NewSync(NewEventLog(&fakeStore{events: pageOf(1)}, nil), cursors, stats)

	_, err := sync.Pull(context.Background(), "phone-1", 0, 10)

	require.ErrorContains(t, err, "database is locked")
	require.Empty(t, stats.calls)
}
