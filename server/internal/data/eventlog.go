package data

import (
	"context"
	"database/sql"
	"fmt"

	"github.com/kdimtricp/setlog/server/internal/model/setlog"
)

const insertEvent = `
INSERT INTO events (event_id, device_id, device_seq, occurred_at, op, kind, entity_id, payload)
VALUES (?, ?, ?, ?, ?, ?, ?, ?)
ON CONFLICT(event_id) DO NOTHING`

const selectLastServerSeq = `SELECT COALESCE(MAX(server_seq), 0) FROM events`

type EventStore struct {
	db *sql.DB
}

func NewEventStore(db *sql.DB) *EventStore {
	return &EventStore{db: db}
}

func (s *EventStore) AppendEvents(ctx context.Context, events []setlog.Event) (setlog.AppendResult, error) {
	tx, err := s.db.BeginTx(ctx, nil)
	if err != nil {
		return setlog.AppendResult{}, fmt.Errorf("begin append: %w", err)
	}
	defer func() { _ = tx.Rollback() }()

	stmt, err := tx.PrepareContext(ctx, insertEvent)
	if err != nil {
		return setlog.AppendResult{}, fmt.Errorf("prepare insert: %w", err)
	}
	defer stmt.Close()

	var res setlog.AppendResult
	for _, e := range events {
		result, err := stmt.ExecContext(ctx, e.EventID, e.DeviceID, e.DeviceSeq,
			e.OccurredAt.UTC().UnixNano(), e.Op.String(), e.Kind.String(), e.EntityID, e.Payload)
		if err != nil {
			return setlog.AppendResult{}, fmt.Errorf("insert event %s: %w", e.EventID, err)
		}

		inserted, err := result.RowsAffected()
		if err != nil {
			return setlog.AppendResult{}, fmt.Errorf("rows affected for event %s: %w", e.EventID, err)
		}
		res.Inserted += int(inserted)
	}

	if err := tx.QueryRowContext(ctx, selectLastServerSeq).Scan(&res.LastServerSeq); err != nil {
		return setlog.AppendResult{}, fmt.Errorf("read last server_seq: %w", err)
	}

	if err := tx.Commit(); err != nil {
		return setlog.AppendResult{}, fmt.Errorf("commit append: %w", err)
	}

	return res, nil
}
