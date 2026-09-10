package data

import (
	"context"
	"database/sql"
	"path/filepath"
	"testing"
	"time"

	"github.com/stretchr/testify/require"

	"github.com/kdimtricp/setlog/server/internal/model/setlog"
)

func event(id string, op setlog.Op) setlog.Event {
	e := setlog.Event{
		EventID:    id,
		DeviceID:   "watch-1",
		DeviceSeq:  1,
		OccurredAt: time.Date(2026, 9, 9, 12, 0, 0, 123456789, time.UTC),
		Op:         op,
		Kind:       setlog.KindSet,
		EntityID:   "set-1",
	}
	if op == setlog.OpUpsert {
		e.Payload = []byte("payload-" + id)
	}

	return e
}

func storedSeqs(t *testing.T, db *sql.DB) map[string]int64 {
	t.Helper()

	rows, err := db.Query(`SELECT event_id, server_seq FROM events ORDER BY server_seq`)
	require.NoError(t, err)
	defer rows.Close()

	seqs := map[string]int64{}
	for rows.Next() {
		var (
			id  string
			seq int64
		)
		require.NoError(t, rows.Scan(&id, &seq))
		seqs[id] = seq
	}
	require.NoError(t, rows.Err())

	return seqs
}

func TestAppendAssignsSequence(t *testing.T) {
	db := openMigrated(t, filepath.Join(t.TempDir(), "setlog.db"))
	store := NewEventStore(db)

	res, err := store.AppendEvents(context.Background(), []setlog.Event{
		event("e1", setlog.OpUpsert),
		event("e2", setlog.OpUpsert),
		event("e3", setlog.OpDelete),
	})
	require.NoError(t, err)
	require.Equal(t, 3, res.Inserted)
	require.Equal(t, int64(3), res.LastServerSeq)
	require.Equal(t, map[string]int64{"e1": 1, "e2": 2, "e3": 3}, storedSeqs(t, db))
}

func TestAppendIsIdempotent(t *testing.T) {
	db := openMigrated(t, filepath.Join(t.TempDir(), "setlog.db"))
	store := NewEventStore(db)
	batch := []setlog.Event{
		event("e1", setlog.OpUpsert),
		event("e2", setlog.OpUpsert),
		event("e3", setlog.OpUpsert),
	}

	_, err := store.AppendEvents(context.Background(), batch)
	require.NoError(t, err)

	again, err := store.AppendEvents(context.Background(), batch)
	require.NoError(t, err)
	require.Equal(t, 0, again.Inserted)
	require.Equal(t, int64(3), again.LastServerSeq)
	require.Len(t, storedSeqs(t, db), 3)

	mixed, err := store.AppendEvents(context.Background(), []setlog.Event{
		event("e3", setlog.OpUpsert),
		event("e4", setlog.OpUpsert),
	})
	require.NoError(t, err)
	require.Equal(t, 1, mixed.Inserted)
	require.Equal(t, int64(4), mixed.LastServerSeq)
	require.Equal(t, map[string]int64{"e1": 1, "e2": 2, "e3": 3, "e4": 4}, storedSeqs(t, db))
}

func TestAppendDuplicateWithinBatch(t *testing.T) {
	db := openMigrated(t, filepath.Join(t.TempDir(), "setlog.db"))
	store := NewEventStore(db)

	res, err := store.AppendEvents(context.Background(), []setlog.Event{
		event("e1", setlog.OpUpsert),
		event("e1", setlog.OpUpsert),
	})
	require.NoError(t, err)
	require.Equal(t, 1, res.Inserted)
	require.Equal(t, int64(1), res.LastServerSeq)
	require.Len(t, storedSeqs(t, db), 1)
}

func TestAppendEmptyBatchReportsLastSeq(t *testing.T) {
	db := openMigrated(t, filepath.Join(t.TempDir(), "setlog.db"))
	store := NewEventStore(db)

	_, err := store.AppendEvents(context.Background(), []setlog.Event{event("e1", setlog.OpUpsert)})
	require.NoError(t, err)

	res, err := store.AppendEvents(context.Background(), nil)
	require.NoError(t, err)
	require.Equal(t, 0, res.Inserted)
	require.Equal(t, int64(1), res.LastServerSeq)
}
