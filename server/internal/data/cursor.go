package data

import (
	"context"
	"database/sql"
	"fmt"
	"time"
)

const upsertCursor = `
INSERT OR REPLACE INTO device_cursors (device_id, last_server_seq, pulled_at) VALUES (?, ?, ?)`

type CursorStore struct {
	db *sql.DB
}

func NewCursorStore(db *sql.DB) *CursorStore {
	return &CursorStore{db: db}
}

func (s *CursorStore) RecordCursor(ctx context.Context, deviceID string, seq int64, at time.Time) error {
	if _, err := s.db.ExecContext(ctx, upsertCursor, deviceID, seq, at.UTC().UnixNano()); err != nil {
		return fmt.Errorf("record cursor of device %s: %w", deviceID, err)
	}

	return nil
}
