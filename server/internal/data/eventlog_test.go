package data

import (
	"context"
	"database/sql"
	"fmt"
	"path/filepath"
	"slices"
	"sync"
	"testing"
	"time"

	"github.com/stretchr/testify/require"

	"github.com/kdimtricp/setlog/server/internal/conf"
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
		e.Entity = setlog.Set{ID: "set-1"}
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

func storedPayloadIsNull(t *testing.T, db *sql.DB, id string) bool {
	t.Helper()

	var isNull bool
	require.NoError(t, db.QueryRow(`SELECT payload IS NULL FROM events WHERE event_id = ?`, id).Scan(&isNull))

	return isNull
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

func TestAppendEmptyPayloadStoresAsNull(t *testing.T) {
	db := openMigrated(t, filepath.Join(t.TempDir(), "setlog.db"))
	store := NewEventStore(db)

	e := event("e1", setlog.OpUpsert)
	e.Payload = []byte{}

	_, err := store.AppendEvents(context.Background(), []setlog.Event{e})
	require.NoError(t, err)
	require.True(t, storedPayloadIsNull(t, db, "e1"))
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

func TestEventsAfterPaginates(t *testing.T) {
	db := openMigrated(t, filepath.Join(t.TempDir(), "setlog.db"))
	store := NewEventStore(db)

	_, err := store.AppendEvents(context.Background(), []setlog.Event{
		event("e1", setlog.OpUpsert),
		event("e2", setlog.OpUpsert),
		event("e3", setlog.OpUpsert),
	})
	require.NoError(t, err)

	first, err := store.EventsAfter(context.Background(), 0, 2)
	require.NoError(t, err)
	require.Len(t, first, 2)
	require.Equal(t, int64(1), first[0].ServerSeq)
	require.Equal(t, int64(2), first[1].ServerSeq)

	rest, err := store.EventsAfter(context.Background(), 2, 100)
	require.NoError(t, err)
	require.Len(t, rest, 1)
	require.Equal(t, "e3", rest[0].EventID)

	tail, err := store.EventsAfter(context.Background(), 3, 100)
	require.NoError(t, err)
	require.Empty(t, tail)
}

func TestReopenedFileKeepsEverything(t *testing.T) {
	path := filepath.Join(t.TempDir(), "setlog.db")
	db := openMigrated(t, path)
	upsert, deleted := event("e1", setlog.OpUpsert), event("e2", setlog.OpDelete)

	_, err := NewEventStore(db).AppendEvents(context.Background(), []setlog.Event{upsert, deleted})
	require.NoError(t, err)
	require.NoError(t, db.Close())

	reopened, err := Open(conf.Data{SQLitePath: path})
	require.NoError(t, err)
	t.Cleanup(func() { _ = reopened.Close() })

	got, err := NewEventStore(reopened).EventsAfter(context.Background(), 0, 10)
	require.NoError(t, err)
	require.Len(t, got, 2)

	require.Equal(t, upsert.EventID, got[0].EventID)
	require.Equal(t, upsert.DeviceID, got[0].DeviceID)
	require.Equal(t, upsert.DeviceSeq, got[0].DeviceSeq)
	require.Equal(t, upsert.EntityID, got[0].EntityID)
	require.Equal(t, upsert.Op, got[0].Op)
	require.Equal(t, upsert.Kind, got[0].Kind)
	require.Equal(t, upsert.Payload, got[0].Payload)
	require.True(t, got[0].OccurredAt.Equal(upsert.OccurredAt))
	require.Same(t, time.UTC, got[0].OccurredAt.Location())
	require.Nil(t, got[1].Payload)
}

func TestConcurrentAppendKeepsSequenceGapless(t *testing.T) {
	path := filepath.Join(t.TempDir(), "setlog.db")
	first := openMigrated(t, path)
	second, err := Open(conf.Data{SQLitePath: path})
	require.NoError(t, err)
	t.Cleanup(func() { _ = second.Close() })

	var wg sync.WaitGroup
	errs := make(chan error, 50)
	for i := range 25 {
		for pool, db := range []*sql.DB{first, second} {
			wg.Add(1)
			go func() {
				defer wg.Done()
				id := fmt.Sprintf("e-%d-%d", pool, i)
				_, err := NewEventStore(db).AppendEvents(
					context.Background(), []setlog.Event{event(id, setlog.OpUpsert)})
				errs <- err
			}()
		}
	}
	wg.Wait()
	close(errs)

	for err := range errs {
		require.NoError(t, err)
	}

	stored := storedSeqs(t, first)
	require.Len(t, stored, 50)
	seqs := make([]int64, 0, len(stored))
	for _, seq := range stored {
		seqs = append(seqs, seq)
	}
	slices.Sort(seqs)
	for i, seq := range seqs {
		require.Equal(t, int64(i+1), seq)
	}
}
