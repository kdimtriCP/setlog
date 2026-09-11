package main

import (
	"context"
	"path/filepath"
	"testing"

	"github.com/stretchr/testify/require"

	"github.com/kdimtricp/setlog/server/internal/conf"
	"github.com/kdimtricp/setlog/server/internal/data"
)

func TestMigrateVerbCreatesSchema(t *testing.T) {
	cfg := conf.Data{SQLitePath: filepath.Join(t.TempDir(), "setlog.db")}

	require.NoError(t, migrate(context.Background(), cfg))
	require.NoError(t, migrate(context.Background(), cfg))

	db, err := data.Open(cfg)
	require.NoError(t, err)
	t.Cleanup(func() { _ = db.Close() })

	var name string
	require.NoError(t, db.QueryRow(
		`SELECT name FROM sqlite_master WHERE type='table' AND name='events'`).Scan(&name))
	require.Equal(t, "events", name)
}
