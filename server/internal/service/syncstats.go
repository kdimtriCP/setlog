package service

import (
	"context"
	"encoding/json"
	"fmt"
	"io"
	"time"

	"github.com/kdimtricp/setlog/server/internal/biz"
	"github.com/kdimtricp/setlog/server/internal/model/setlog"
)

type StatsService struct {
	stats biz.SyncStatsReader
}

func NewStatsService(stats biz.SyncStatsReader) *StatsService {
	return &StatsService{stats: stats}
}

type statsJSON struct {
	Log     logJSON      `json:"log"`
	Totals  countsJSON   `json:"totals"`
	Devices []deviceJSON `json:"devices"`
}

type logJSON struct {
	Events        int64 `json:"events"`
	LastServerSeq int64 `json:"last_server_seq"`
}

type countsJSON struct {
	Pushes     int64            `json:"pushes"`
	Pulls      int64            `json:"pulls"`
	Accepted   int64            `json:"accepted"`
	Duplicates int64            `json:"duplicates"`
	Rejected   map[string]int64 `json:"rejected"`
}

type deviceJSON struct {
	DeviceID string `json:"device_id"`
	countsJSON
	LastPushAt *time.Time  `json:"last_push_at"`
	Cursor     *cursorJSON `json:"cursor"`
}

type cursorJSON struct {
	LastServerSeq int64     `json:"last_server_seq"`
	PulledAt      time.Time `json:"pulled_at"`
}

func (s *StatsService) WriteJSON(ctx context.Context, out io.Writer) error {
	stats, err := s.stats.SyncStats(ctx)
	if err != nil {
		return err
	}

	enc := json.NewEncoder(out)
	enc.SetIndent("", "  ")
	if err := enc.Encode(statsToJSON(stats)); err != nil {
		return fmt.Errorf("write stats: %w", err)
	}

	return nil
}

func statsToJSON(s setlog.SyncStats) statsJSON {
	out := statsJSON{
		Log:     logJSON{Events: s.LogEvents, LastServerSeq: s.LastServerSeq},
		Totals:  countsJSON{Rejected: map[string]int64{}},
		Devices: make([]deviceJSON, 0, len(s.Devices)),
	}
	for _, d := range s.Devices {
		device := deviceJSON{DeviceID: d.DeviceID, countsJSON: countsJSON{Rejected: map[string]int64{}}}
		device.add(d.SyncCounts)
		out.Totals.add(d.SyncCounts)
		if !d.LastPushAt.IsZero() {
			device.LastPushAt = &d.LastPushAt
		}
		if d.Cursor != nil {
			device.Cursor = &cursorJSON{LastServerSeq: d.Cursor.LastServerSeq, PulledAt: d.Cursor.PulledAt}
		}
		out.Devices = append(out.Devices, device)
	}

	return out
}

func (c *countsJSON) add(counts setlog.SyncCounts) {
	c.Pushes += counts.Pushes
	c.Pulls += counts.Pulls
	c.Accepted += counts.Accepted
	c.Duplicates += counts.Duplicates
	for reason, events := range counts.Rejected {
		c.Rejected[reason] += events
	}
}
