package data

import (
	"context"
	"path/filepath"
	"sync"
	"testing"
	"time"

	"github.com/stretchr/testify/require"

	"github.com/kdimtricp/setlog/server/internal/model/setlog"
)

func TestAddCountsAccumulates(t *testing.T) {
	db := openMigrated(t, filepath.Join(t.TempDir(), "setlog.db"))
	store := NewSyncStatsStore(db)
	t1 := time.Date(2026, 12, 22, 10, 0, 0, 123456789, time.UTC)
	t2 := t1.Add(time.Minute)
	t3 := t2.Add(time.Minute)

	for _, step := range []struct {
		device string
		counts setlog.SyncCounts
		at     time.Time
	}{
		{"phone-1", setlog.SyncCounts{Pushes: 1, Accepted: 3, Duplicates: 2}, t1},
		{"phone-1", setlog.SyncCounts{Pushes: 1, Rejected: map[string]int64{"INVALID_EVENT": 4}}, t1},
		{"phone-1", setlog.SyncCounts{Pushes: 1, Rejected: map[string]int64{"INVALID_EVENT": 1}}, t1},
		{"phone-1", setlog.SyncCounts{Pushes: 1, Accepted: 1, Rejected: map[string]int64{"INTERNAL": 5}}, t2},
		{"phone-1", setlog.SyncCounts{Pulls: 1}, t3},
		{"phone-2", setlog.SyncCounts{Pulls: 1}, t3},
	} {
		require.NoError(t, store.AddCounts(context.Background(), step.device, step.counts, step.at))
	}

	got, err := store.SyncStats(context.Background())

	require.NoError(t, err)
	require.Equal(t, setlog.SyncStats{Devices: []setlog.DeviceStats{
		{
			DeviceID: "phone-1",
			SyncCounts: setlog.SyncCounts{
				Pushes: 4, Pulls: 1, Accepted: 4, Duplicates: 2,
				Rejected: map[string]int64{"INVALID_EVENT": 5, "INTERNAL": 5},
			},
			LastPushAt: t2,
		},
		{DeviceID: "phone-2", SyncCounts: setlog.SyncCounts{Pulls: 1}},
	}}, got)
}

func TestAddCountsConcurrent(t *testing.T) {
	db := openMigrated(t, filepath.Join(t.TempDir(), "setlog.db"))
	store := NewSyncStatsStore(db)
	at := time.Date(2026, 12, 22, 10, 0, 0, 0, time.UTC)

	errs := make([]error, 8)
	var wg sync.WaitGroup
	for i := range errs {
		wg.Go(func() {
			for range 5 {
				if err := store.AddCounts(context.Background(), "phone-1", setlog.SyncCounts{
					Pushes: 1, Accepted: 2, Rejected: map[string]int64{"INVALID_EVENT": 3},
				}, at); err != nil {
					errs[i] = err
					return
				}
			}
		})
	}
	wg.Wait()
	for _, err := range errs {
		require.NoError(t, err)
	}

	got, err := store.SyncStats(context.Background())

	require.NoError(t, err)
	require.Len(t, got.Devices, 1)
	require.Equal(t, setlog.SyncCounts{
		Pushes: 40, Accepted: 80, Rejected: map[string]int64{"INVALID_EVENT": 120},
	}, got.Devices[0].SyncCounts)
}

func TestSyncStatsLogAndCursorWithoutCounters(t *testing.T) {
	db := openMigrated(t, filepath.Join(t.TempDir(), "setlog.db"))
	at := time.Date(2026, 9, 15, 10, 0, 0, 123456789, time.UTC)
	_, err := db.Exec(`INSERT INTO events (server_seq, event_id, device_id, device_seq, occurred_at, op, kind, entity_id)
VALUES (4, 'e1', 'watch-1', 1, 1, 'delete', 'set', 's1'), (9, 'e2', 'watch-1', 2, 1, 'delete', 'set', 's2')`)
	require.NoError(t, err)
	require.NoError(t, NewCursorStore(db).RecordCursor(context.Background(), "phone-1", 4, at))

	got, err := NewSyncStatsStore(db).SyncStats(context.Background())

	require.NoError(t, err)
	require.Equal(t, setlog.SyncStats{
		LogEvents: 2, LastServerSeq: 9,
		Devices: []setlog.DeviceStats{
			{DeviceID: "phone-1", Cursor: &setlog.DeviceCursor{LastServerSeq: 4, PulledAt: at}},
		},
	}, got)
}

func TestSyncStatsEmpty(t *testing.T) {
	db := openMigrated(t, filepath.Join(t.TempDir(), "setlog.db"))

	got, err := NewSyncStatsStore(db).SyncStats(context.Background())

	require.NoError(t, err)
	require.Equal(t, setlog.SyncStats{}, got)
}
