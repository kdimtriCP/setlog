package data

import (
	"context"
	"database/sql"
	"path/filepath"
	"testing"

	"github.com/stretchr/testify/require"

	"github.com/kdimtricp/setlog/server/internal/conf"
)

func openMigrated(t *testing.T, path string) *sql.DB {
	t.Helper()

	db, err := Open(conf.Data{SQLitePath: path})
	require.NoError(t, err)
	t.Cleanup(func() { _ = db.Close() })
	require.NoError(t, Migrate(context.Background(), db))

	return db
}

func TestOpenEnablesWAL(t *testing.T) {
	db := openMigrated(t, filepath.Join(t.TempDir(), "setlog.db"))

	var mode string
	require.NoError(t, db.QueryRow(`PRAGMA journal_mode`).Scan(&mode))
	require.Equal(t, "wal", mode)

	var busyTimeout int
	require.NoError(t, db.QueryRow(`PRAGMA busy_timeout`).Scan(&busyTimeout))
	require.Equal(t, 4000, busyTimeout)
}

func TestMigrateIsIdempotent(t *testing.T) {
	db := openMigrated(t, filepath.Join(t.TempDir(), "setlog.db"))
	require.NoError(t, Migrate(context.Background(), db))

	var tables int
	require.NoError(t, db.QueryRow(
		`SELECT count(*) FROM sqlite_master WHERE type='table' AND name='events'`).Scan(&tables))
	require.Equal(t, 1, tables)

	var version int64
	require.NoError(t, db.QueryRow(`SELECT max(version_id) FROM goose_db_version`).Scan(&version))
	require.Equal(t, int64(3), version)
}
