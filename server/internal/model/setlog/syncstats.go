package setlog

import "time"

type SyncCounts struct {
	Pushes     int64
	Pulls      int64
	Accepted   int64
	Duplicates int64
	Rejected   map[string]int64
}

type DeviceCursor struct {
	LastServerSeq int64
	PulledAt      time.Time
}

type DeviceStats struct {
	DeviceID string
	SyncCounts
	LastPushAt time.Time
	Cursor     *DeviceCursor
}

type SyncStats struct {
	LogEvents     int64
	LastServerSeq int64
	Devices       []DeviceStats
}
