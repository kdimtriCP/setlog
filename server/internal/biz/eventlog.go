package biz

import (
	"context"
	"errors"
	"fmt"
	"slices"
	"time"

	"github.com/kdimtricp/setlog/server/internal/model/setlog"
)

var ErrInvalidEvent = errors.New("invalid event")

var ErrLimitExceeded = errors.New("limit exceeded")

const (
	defaultReadLimit = 500
	maxReadLimit     = 1000
	maxAppendBatch   = 1000
)

type EventStore interface {
	AppendEvents(ctx context.Context, events []setlog.Event) (setlog.AppendResult, error)
	EventsAfter(ctx context.Context, after int64, limit int) ([]setlog.Event, error)
}

type EventLog struct {
	store  EventStore
	decode PayloadDecoder
}

func NewEventLog(store EventStore, decode PayloadDecoder) *EventLog {
	return &EventLog{store: store, decode: decode}
}

func (l *EventLog) Append(ctx context.Context, events []setlog.Event) (setlog.AppendResult, error) {
	if len(events) > maxAppendBatch {
		return setlog.AppendResult{}, fmt.Errorf("%w: %d events, at most %d",
			ErrLimitExceeded, len(events), maxAppendBatch)
	}

	batch, err := l.admit(events)
	if err != nil {
		return setlog.AppendResult{}, err
	}

	return l.store.AppendEvents(ctx, batch)
}

func (l *EventLog) admit(events []setlog.Event) ([]setlog.Event, error) {
	batch := slices.Clone(events)
	for i, e := range batch {
		if err := validateEvent(e); err != nil {
			return nil, err
		}
		if e.Op != setlog.OpUpsert {
			continue
		}

		entity, err := decodeEntity(l.decode, e)
		if err != nil {
			return nil, err
		}
		batch[i].Entity = entity
	}

	return batch, nil
}

func (l *EventLog) Read(ctx context.Context, after int64, limit int) (setlog.Page, error) {
	switch {
	case limit <= 0:
		limit = defaultReadLimit
	case limit > maxReadLimit:
		return setlog.Page{}, fmt.Errorf("%w: limit %d, at most %d", ErrLimitExceeded, limit, maxReadLimit)
	}

	events, err := l.store.EventsAfter(ctx, after, limit+1)
	if err != nil {
		return setlog.Page{}, err
	}

	page := setlog.Page{Events: events, NextAfter: after}
	if len(events) > limit {
		page.Events = events[:limit]
		page.HasMore = true
	}
	if n := len(page.Events); n > 0 {
		page.NextAfter = page.Events[n-1].ServerSeq
	}

	return page, nil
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
	case !time.Unix(0, e.OccurredAt.UnixNano()).Equal(e.OccurredAt):
		return fmt.Errorf("%w: event %s: occurred_at outside int64 nanosecond range", ErrInvalidEvent, e.EventID)
	case e.Op == setlog.OpUpsert && len(e.Payload) == 0:
		return fmt.Errorf("%w: event %s: upsert without payload", ErrInvalidEvent, e.EventID)
	case e.Op == setlog.OpDelete && len(e.Payload) > 0:
		return fmt.Errorf("%w: event %s: delete with payload", ErrInvalidEvent, e.EventID)
	}

	return nil
}
