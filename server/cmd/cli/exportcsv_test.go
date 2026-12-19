package main

import (
	"bytes"
	"context"
	"encoding/csv"
	"os"
	"path/filepath"
	"strconv"
	"strings"
	"testing"

	"github.com/stretchr/testify/require"

	"github.com/kdimtricp/setlog/server/internal/conf"
)

func runExport(t *testing.T, cfg conf.Data, args ...string) string {
	t.Helper()

	var out bytes.Buffer
	require.NoError(t, exportCSV(context.Background(), cfg, args, &out))
	path := filepath.Join(t.TempDir(), "export.csv")
	require.NoError(t, os.WriteFile(path, out.Bytes(), 0o600))

	return path
}

func normalisedRecords(t *testing.T, path string) [][]string {
	t.Helper()

	f, err := os.Open(path)
	require.NoError(t, err)
	defer f.Close()
	records, err := csv.NewReader(f).ReadAll()
	require.NoError(t, err)

	for _, r := range records[1:] {
		r[1], r[3] = strings.TrimSpace(r[1]), strings.TrimSpace(r[3])
		for i := 5; i <= 9; i++ {
			if r[i] == "" {
				continue
			}
			v, err := strconv.ParseFloat(r[i], 64)
			require.NoError(t, err)
			r[i] = strconv.FormatFloat(v, 'f', -1, 64)
		}
	}

	return records
}

func requireRoundTrip(t *testing.T, source string, events int) {
	t.Helper()
	cfg := conf.Data{SQLitePath: filepath.Join(t.TempDir(), "setlog.db")}
	runImport(t, cfg, source)
	db := openDB(t, cfg)
	imported := dump(t, db)

	exported := runExport(t, cfg)
	require.Equal(t, normalisedRecords(t, source), normalisedRecords(t, exported))

	out := runImport(t, cfg, exported)
	require.True(t, strings.HasPrefix(out, "events: "+strconv.Itoa(events)+" (0 new, "+strconv.Itoa(events)+" skipped)\n"), out)
	require.Equal(t, imported, dump(t, db))
	require.Equal(t, []int64{int64(events)}, column[int64](t, db, "SELECT count(*) FROM events"))
}

func TestExportRoundTripGolden(t *testing.T) {
	requireGolden(t)
	requireRoundTrip(t, goldenCSV, 272)
}

func TestExportRoundTrip(t *testing.T) {
	requireRoundTrip(t, writeCSV(t, twoWorkoutsCSV), 11)
}

func TestExportZone(t *testing.T) {
	cfg := conf.Data{SQLitePath: filepath.Join(t.TempDir(), "setlog.db")}
	runImport(t, cfg, writeCSV(t, twoWorkoutsCSV), "--tz", "UTC")

	records := normalisedRecords(t, runExport(t, cfg, "--tz", "Asia/Tokyo"))

	require.Equal(t, "2026-09-01 19:00:00", records[1][0])
}

func TestExportEmptyDatabase(t *testing.T) {
	cfg := conf.Data{SQLitePath: filepath.Join(t.TempDir(), "setlog.db")}

	content, err := os.ReadFile(runExport(t, cfg))
	require.NoError(t, err)
	require.Equal(t, "Date,Workout Name,Duration,Exercise Name,Set Order,Weight,Reps,Distance,Seconds,RPE\n", string(content))
}
