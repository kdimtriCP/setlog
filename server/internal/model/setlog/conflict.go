package setlog

import "time"

type Version struct {
	OccurredAt time.Time
	EventID    string
}

func (v Version) After(w Version) bool {
	if !v.OccurredAt.Equal(w.OccurredAt) {
		return v.OccurredAt.After(w.OccurredAt)
	}

	return v.EventID > w.EventID
}

func (e Event) Version() Version {
	return Version{OccurredAt: e.OccurredAt, EventID: e.EventID}
}
