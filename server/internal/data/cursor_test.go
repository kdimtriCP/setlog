package data

import (
	"context"
	"fmt"
	"path/filepath"
	"testing"
	"time"

	"github.com/stretchr/testify/require"
)

func TestRecordCursorOverwrites(t *testing.T) {
	db := openMigrated(t, filepath.Join(t.TempDir(), "setlog.db"))
	store := NewCursorStore(db)
	t1 := time.Date(2026, 9, 15, 10, 0, 0, 123456789, time.UTC)
	t2 := t1.Add(time.Minute)

	require.NoError(t, store.RecordCursor(context.Background(), "phone-1", 5, t1))
	require.NoError(t, store.RecordCursor(context.Background(), "watch-1", 3, t1))
	require.NoError(t, store.RecordCursor(context.Background(), "phone-1", 0, t2))

	rows, err := db.Query(`SELECT device_id, last_server_seq, pulled_at FROM device_cursors ORDER BY device_id`)
	require.NoError(t, err)
	defer rows.Close()

	var got []string
	for rows.Next() {
		var (
			device string
			seq    int64
			nanos  int64
		)
		require.NoError(t, rows.Scan(&device, &seq, &nanos))
		got = append(got, fmt.Sprintf("%s %d %d", device, seq, nanos))
	}
	require.NoError(t, rows.Err())

	require.Equal(t, []string{
		fmt.Sprintf("phone-1 0 %d", t2.UnixNano()),
		fmt.Sprintf("watch-1 3 %d", t1.UnixNano()),
	}, got)
}
