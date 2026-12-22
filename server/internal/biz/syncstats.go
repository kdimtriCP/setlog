package biz

import (
	"context"
	"log/slog"
	"time"

	"github.com/kdimtricp/setlog/server/internal/model/setlog"
)

type SyncStatsStore interface {
	AddCounts(ctx context.Context, deviceID string, counts setlog.SyncCounts, at time.Time) error
}

type SyncStatsReader interface {
	SyncStats(ctx context.Context) (setlog.SyncStats, error)
}

func (s *Sync) CountRejected(ctx context.Context, deviceID, reason string, events int) {
	s.count(ctx, deviceID, setlog.SyncCounts{Pushes: 1, Rejected: map[string]int64{reason: int64(events)}})
}

func (s *Sync) count(ctx context.Context, deviceID string, counts setlog.SyncCounts) {
	if err := s.stats.AddCounts(ctx, deviceID, counts, time.Now().UTC()); err != nil {
		slog.ErrorContext(ctx, "count sync", "device_id", deviceID, "err", err)
	}
}
