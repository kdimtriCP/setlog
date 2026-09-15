package data

import (
	"context"
	"database/sql"
	"fmt"
	"time"

	"github.com/kdimtricp/setlog/server/internal/model/setlog"
)

const insertEvent = `
INSERT INTO events (event_id, device_id, device_seq, occurred_at, op, kind, entity_id, payload)
VALUES (?, ?, ?, ?, ?, ?, ?, ?)
ON CONFLICT(event_id) DO NOTHING`

const selectLastServerSeq = `SELECT COALESCE(MAX(server_seq), 0) FROM events`

const selectEventsAfter = `
SELECT server_seq, event_id, device_id, device_seq, occurred_at, op, kind, entity_id, payload
FROM events WHERE server_seq > ? ORDER BY server_seq LIMIT ?`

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
		payload := e.Payload
		if len(payload) == 0 {
			payload = nil
		}

		result, err := stmt.ExecContext(ctx, e.EventID, e.DeviceID, e.DeviceSeq,
			e.OccurredAt.UTC().UnixNano(), e.Op.String(), e.Kind.String(), e.EntityID, payload)
		if err != nil {
			return setlog.AppendResult{}, fmt.Errorf("insert event %s: %w", e.EventID, err)
		}

		inserted, err := result.RowsAffected()
		if err != nil {
			return setlog.AppendResult{}, fmt.Errorf("rows affected for event %s: %w", e.EventID, err)
		}
		res.Inserted += int(inserted)
		if inserted == 0 {
			continue
		}

		if err := applyEvent(ctx, tx, e); err != nil {
			return setlog.AppendResult{}, fmt.Errorf("project event %s: %w", e.EventID, err)
		}
	}

	if err := tx.QueryRowContext(ctx, selectLastServerSeq).Scan(&res.LastServerSeq); err != nil {
		return setlog.AppendResult{}, fmt.Errorf("read last server_seq: %w", err)
	}

	if err := tx.Commit(); err != nil {
		return setlog.AppendResult{}, fmt.Errorf("commit append: %w", err)
	}

	return res, nil
}

func (s *EventStore) EventsAfter(ctx context.Context, after int64, limit int) ([]setlog.Event, error) {
	rows, err := s.db.QueryContext(ctx, selectEventsAfter, after, limit)
	if err != nil {
		return nil, fmt.Errorf("select events after %d: %w", after, err)
	}
	defer rows.Close()

	return scanEvents(rows)
}

func scanEvents(rows *sql.Rows) ([]setlog.Event, error) {
	var events []setlog.Event
	for rows.Next() {
		var (
			e     setlog.Event
			nanos int64
			op    string
			kind  string
			err   error
		)
		if err = rows.Scan(&e.ServerSeq, &e.EventID, &e.DeviceID, &e.DeviceSeq,
			&nanos, &op, &kind, &e.EntityID, &e.Payload); err != nil {
			return nil, fmt.Errorf("scan event: %w", err)
		}

		if e.Op, err = setlog.ParseOp(op); err != nil {
			return nil, fmt.Errorf("event %s: %w", e.EventID, err)
		}
		if e.Kind, err = setlog.ParseEntityKind(kind); err != nil {
			return nil, fmt.Errorf("event %s: %w", e.EventID, err)
		}
		e.OccurredAt = time.Unix(0, nanos).UTC()

		events = append(events, e)
	}
	if err := rows.Err(); err != nil {
		return nil, fmt.Errorf("iterate events: %w", err)
	}

	return events, nil
}
