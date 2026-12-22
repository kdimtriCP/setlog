package main

import (
	"bytes"
	"context"
	"io"
	"path/filepath"
	"testing"

	"github.com/stretchr/testify/require"

	"github.com/kdimtricp/setlog/server/internal/conf"
)

func TestStatsImportIsNotAPush(t *testing.T) {
	cfg := conf.Data{SQLitePath: filepath.Join(t.TempDir(), "setlog.db")}
	runImport(t, cfg, writeCSV(t, twoWorkoutsCSV), "--tz", "UTC")

	var out bytes.Buffer
	require.NoError(t, stats(context.Background(), cfg, nil, &out))

	require.JSONEq(t, `{"log": {"events": 11, "last_server_seq": 11},
"totals": {"pushes": 0, "pulls": 0, "accepted": 0, "duplicates": 0, "rejected": {}}, "devices": []}`, out.String())
}

func TestStatsRejectsArguments(t *testing.T) {
	cfg := conf.Data{SQLitePath: filepath.Join(t.TempDir(), "setlog.db")}

	require.EqualError(t, stats(context.Background(), cfg, []string{"--json"}, io.Discard), "stats: takes no arguments")
	require.NoFileExists(t, cfg.SQLitePath)
}
