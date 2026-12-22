package data

import (
	"context"
	"database/sql"
	"fmt"
	"time"

	"github.com/kdimtricp/setlog/server/internal/model/setlog"
)

const addSyncCounters = `
INSERT INTO device_sync_counters (device_id, pushes, pulls, accepted, duplicates, pushed_at)
VALUES (?, ?, ?, ?, ?, ?)
ON CONFLICT(device_id) DO UPDATE SET
    pushes     = pushes + excluded.pushes,
    pulls      = pulls + excluded.pulls,
    accepted   = accepted + excluded.accepted,
    duplicates = duplicates + excluded.duplicates,
    pushed_at  = COALESCE(excluded.pushed_at, pushed_at)`

const addRejections = `
INSERT INTO device_rejections (device_id, reason, events) VALUES (?, ?, ?)
ON CONFLICT(device_id, reason) DO UPDATE SET events = events + excluded.events`

const selectLogStats = `SELECT count(*), COALESCE(MAX(server_seq), 0) FROM events`

const selectDeviceStats = `
SELECT device_id, COALESCE(c.pushes, 0), COALESCE(c.pulls, 0), COALESCE(c.accepted, 0),
       COALESCE(c.duplicates, 0), c.pushed_at, k.last_server_seq, k.pulled_at
FROM device_sync_counters c FULL JOIN device_cursors k USING (device_id)
ORDER BY device_id`

const selectRejections = `SELECT device_id, reason, events FROM device_rejections`

type SyncStatsStore struct {
	db *sql.DB
}

func NewSyncStatsStore(db *sql.DB) *SyncStatsStore {
	return &SyncStatsStore{db: db}
}

func (s *SyncStatsStore) AddCounts(ctx context.Context, deviceID string, counts setlog.SyncCounts, at time.Time) error {
	tx, err := s.db.BeginTx(ctx, nil)
	if err != nil {
		return fmt.Errorf("begin sync counters: %w", err)
	}
	defer func() { _ = tx.Rollback() }()

	pushedAt := sql.NullInt64{Int64: at.UTC().UnixNano(), Valid: counts.Pushes > 0}
	if _, err := tx.ExecContext(ctx, addSyncCounters, deviceID,
		counts.Pushes, counts.Pulls, counts.Accepted, counts.Duplicates, pushedAt); err != nil {
		return fmt.Errorf("add sync counters of device %s: %w", deviceID, err)
	}
	for reason, events := range counts.Rejected {
		if _, err := tx.ExecContext(ctx, addRejections, deviceID, reason, events); err != nil {
			return fmt.Errorf("add %s rejections of device %s: %w", reason, deviceID, err)
		}
	}

	if err := tx.Commit(); err != nil {
		return fmt.Errorf("commit sync counters: %w", err)
	}

	return nil
}

func (s *SyncStatsStore) SyncStats(ctx context.Context) (setlog.SyncStats, error) {
	tx, err := s.db.BeginTx(ctx, &sql.TxOptions{ReadOnly: true})
	if err != nil {
		return setlog.SyncStats{}, fmt.Errorf("begin sync stats: %w", err)
	}
	defer func() { _ = tx.Rollback() }()

	var stats setlog.SyncStats
	if err := tx.QueryRowContext(ctx, selectLogStats).Scan(&stats.LogEvents, &stats.LastServerSeq); err != nil {
		return setlog.SyncStats{}, fmt.Errorf("select log stats: %w", err)
	}
	if stats.Devices, err = deviceStats(ctx, tx); err != nil {
		return setlog.SyncStats{}, err
	}
	rejected, err := rejections(ctx, tx)
	if err != nil {
		return setlog.SyncStats{}, err
	}
	for i, d := range stats.Devices {
		stats.Devices[i].Rejected = rejected[d.DeviceID]
	}

	return stats, nil
}

func deviceStats(ctx context.Context, tx *sql.Tx) ([]setlog.DeviceStats, error) {
	rows, err := tx.QueryContext(ctx, selectDeviceStats)
	if err != nil {
		return nil, fmt.Errorf("select device stats: %w", err)
	}
	defer rows.Close()

	var out []setlog.DeviceStats
	for rows.Next() {
		var (
			d                       setlog.DeviceStats
			pushedAt, seq, pulledAt sql.NullInt64
		)
		if err := rows.Scan(&d.DeviceID, &d.Pushes, &d.Pulls, &d.Accepted, &d.Duplicates,
			&pushedAt, &seq, &pulledAt); err != nil {
			return nil, fmt.Errorf("scan device stats: %w", err)
		}
		if pushedAt.Valid {
			d.LastPushAt = time.Unix(0, pushedAt.Int64).UTC()
		}
		if seq.Valid {
			d.Cursor = &setlog.DeviceCursor{LastServerSeq: seq.Int64, PulledAt: time.Unix(0, pulledAt.Int64).UTC()}
		}
		out = append(out, d)
	}
	if err := rows.Err(); err != nil {
		return nil, fmt.Errorf("iterate device stats: %w", err)
	}

	return out, nil
}

func rejections(ctx context.Context, tx *sql.Tx) (map[string]map[string]int64, error) {
	rows, err := tx.QueryContext(ctx, selectRejections)
	if err != nil {
		return nil, fmt.Errorf("select rejections: %w", err)
	}
	defer rows.Close()

	out := map[string]map[string]int64{}
	for rows.Next() {
		var (
			device, reason string
			events         int64
		)
		if err := rows.Scan(&device, &reason, &events); err != nil {
			return nil, fmt.Errorf("scan rejections: %w", err)
		}
		if out[device] == nil {
			out[device] = map[string]int64{}
		}
		out[device][reason] = events
	}
	if err := rows.Err(); err != nil {
		return nil, fmt.Errorf("iterate rejections: %w", err)
	}

	return out, nil
}
