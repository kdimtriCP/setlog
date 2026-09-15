package setlog

import (
	"testing"
	"time"

	"github.com/stretchr/testify/require"
)

func TestVersionAfter(t *testing.T) {
	t1 := time.Date(2026, 9, 9, 12, 0, 0, 0, time.UTC)
	t2 := t1.Add(time.Second)
	upper := "E621E1F8-C36C-495A-93FC-0C247A3E6E5F"
	lower := "e621e1f8-c36c-495a-93fc-0c247a3e6e5f"

	cases := []struct {
		name string
		v, w Version
		want bool
	}{
		{"later occurred_at wins", Version{t2, "e1"}, Version{t1, "e1"}, true},
		{"earlier occurred_at loses", Version{t1, "e1"}, Version{t2, "e1"}, false},
		{"equal occurred_at, greater event_id wins", Version{t1, "e2"}, Version{t1, "e1"}, true},
		{"equal occurred_at, smaller event_id loses", Version{t1, "e1"}, Version{t1, "e2"}, false},
		{"one nanosecond later wins", Version{t1.Add(time.Nanosecond), "e1"}, Version{t1, "e1"}, true},
		{"one nanosecond earlier loses", Version{t1, "e1"}, Version{t1.Add(time.Nanosecond), "e1"}, false},
		{"time dominates event_id", Version{t2, "e1"}, Version{t1, "e9"}, true},
		{"equal versions do not win", Version{t1, "e1"}, Version{t1, "e1"}, false},
		{"lower case beats upper case byte-wise", Version{t1, lower}, Version{t1, upper}, true},
		{"upper case loses to lower case byte-wise", Version{t1, upper}, Version{t1, lower}, false},
	}

	for _, tc := range cases {
		t.Run(tc.name, func(t *testing.T) {
			require.Equal(t, tc.want, tc.v.After(tc.w))
		})
	}
}
