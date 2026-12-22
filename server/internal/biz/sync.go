package biz

import (
	"context"
	"log/slog"
	"time"

	"github.com/kdimtricp/setlog/server/internal/model/setlog"
)

type CursorStore interface {
	RecordCursor(ctx context.Context, deviceID string, seq int64, at time.Time) error
}

type Sync struct {
	log     *EventLog
	cursors CursorStore
	stats   SyncStatsStore
}

func NewSync(log *EventLog, cursors CursorStore, stats SyncStatsStore) *Sync {
	return &Sync{log: log, cursors: cursors, stats: stats}
}

func (s *Sync) Push(ctx context.Context, deviceID string, events []setlog.Event) (setlog.AppendResult, error) {
	res, err := s.log.Append(ctx, events)
	if err != nil {
		return setlog.AppendResult{}, err
	}

	slog.InfoContext(ctx, "push", "device_id", deviceID, "events", len(events),
		"accepted", res.Inserted, "skipped", len(events)-res.Inserted, "last_server_seq", res.LastServerSeq)
	s.count(ctx, deviceID, setlog.SyncCounts{
		Pushes: 1, Accepted: int64(res.Inserted), Duplicates: int64(len(events) - res.Inserted),
	})

	return res, nil
}

func (s *Sync) Pull(ctx context.Context, deviceID string, after int64, limit int) (setlog.Page, error) {
	page, err := s.log.Read(ctx, after, limit)
	if err != nil {
		return setlog.Page{}, err
	}
	if deviceID != "" {
		if err := s.cursors.RecordCursor(ctx, deviceID, page.NextAfter, time.Now().UTC()); err != nil {
			return setlog.Page{}, err
		}
	}
	s.count(ctx, deviceID, setlog.SyncCounts{Pulls: 1})

	return page, nil
}
