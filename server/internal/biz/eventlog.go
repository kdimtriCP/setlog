package biz

import (
	"context"
	"errors"
	"fmt"

	"github.com/kdimtricp/setlog/server/internal/model/setlog"
)

var ErrInvalidEvent = errors.New("invalid event")

const (
	defaultReadLimit = 500
	maxReadLimit     = 1000
)

type EventStore interface {
	AppendEvents(ctx context.Context, events []setlog.Event) (setlog.AppendResult, error)
	EventsAfter(ctx context.Context, after int64, limit int) ([]setlog.Event, error)
}

type EventLog struct {
	store EventStore
}

func NewEventLog(store EventStore) *EventLog {
	return &EventLog{store: store}
}

func (l *EventLog) Append(ctx context.Context, events []setlog.Event) (setlog.AppendResult, error) {
	for _, e := range events {
		if err := validateEvent(e); err != nil {
			return setlog.AppendResult{}, err
		}
	}

	return l.store.AppendEvents(ctx, events)
}

func validateEvent(e setlog.Event) error {
	switch {
	case e.EventID == "":
		return fmt.Errorf("%w: empty event_id", ErrInvalidEvent)
	case e.EntityID == "":
		return fmt.Errorf("%w: event %s: empty entity_id", ErrInvalidEvent, e.EventID)
	case e.Op == setlog.OpUnspecified:
		return fmt.Errorf("%w: event %s: unspecified op", ErrInvalidEvent, e.EventID)
	case e.Kind == setlog.KindUnspecified:
		return fmt.Errorf("%w: event %s: unspecified kind", ErrInvalidEvent, e.EventID)
	case e.OccurredAt.IsZero():
		return fmt.Errorf("%w: event %s: zero occurred_at", ErrInvalidEvent, e.EventID)
	case e.Op == setlog.OpUpsert && len(e.Payload) == 0:
		return fmt.Errorf("%w: event %s: upsert without payload", ErrInvalidEvent, e.EventID)
	case e.Op == setlog.OpDelete && len(e.Payload) > 0:
		return fmt.Errorf("%w: event %s: delete with payload", ErrInvalidEvent, e.EventID)
	}

	return nil
}
