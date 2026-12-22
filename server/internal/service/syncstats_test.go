package service

import (
	"bytes"
	"context"
	"testing"
	"time"

	"github.com/stretchr/testify/require"

	"github.com/kdimtricp/setlog/server/internal/model/setlog"
)

type fixedStats setlog.SyncStats

func (f fixedStats) SyncStats(context.Context) (setlog.SyncStats, error) {
	return setlog.SyncStats(f), nil
}

func TestWriteStatsJSON(t *testing.T) {
	at := time.Date(2026, 12, 22, 10, 0, 0, 0, time.UTC)
	stats := fixedStats{LogEvents: 6, LastServerSeq: 7, Devices: []setlog.DeviceStats{
		{
			DeviceID: "phone-1",
			SyncCounts: setlog.SyncCounts{
				Pushes: 3, Pulls: 2, Accepted: 5, Duplicates: 1, Rejected: map[string]int64{"INVALID_EVENT": 4},
			},
			LastPushAt: at,
			Cursor:     &setlog.DeviceCursor{LastServerSeq: 7, PulledAt: at.Add(time.Minute)},
		},
		{
			DeviceID: "phone-2",
			SyncCounts: setlog.SyncCounts{
				Pushes: 1, Pulls: 1, Accepted: 1, Duplicates: 1, Rejected: map[string]int64{"INVALID_EVENT": 1},
			},
		},
	}}

	var out bytes.Buffer
	require.NoError(t, NewStatsService(stats).WriteJSON(context.Background(), &out))

	require.JSONEq(t, `{
"log": {"events": 6, "last_server_seq": 7},
"totals": {"pushes": 4, "pulls": 3, "accepted": 6, "duplicates": 2, "rejected": {"INVALID_EVENT": 5}},
"devices": [
  {"device_id": "phone-1", "pushes": 3, "pulls": 2, "accepted": 5, "duplicates": 1,
   "rejected": {"INVALID_EVENT": 4}, "last_push_at": "2026-12-22T10:00:00Z",
   "cursor": {"last_server_seq": 7, "pulled_at": "2026-12-22T10:01:00Z"}},
  {"device_id": "phone-2", "pushes": 1, "pulls": 1, "accepted": 1, "duplicates": 1,
   "rejected": {"INVALID_EVENT": 1}, "last_push_at": null, "cursor": null}
]}`, out.String())
}
