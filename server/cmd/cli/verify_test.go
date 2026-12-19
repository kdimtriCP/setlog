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

func runVerify(t *testing.T, cfg conf.Data) string {
	t.Helper()

	var out bytes.Buffer
	require.NoError(t, verify(context.Background(), cfg, nil, &out))

	return out.String()
}

func TestVerifyGolden(t *testing.T) {
	requireGolden(t)
	cfg := conf.Data{SQLitePath: filepath.Join(t.TempDir(), "setlog.db")}
	runImport(t, cfg, goldenCSV)

	out := runVerify(t, cfg)

	require.Contains(t, out, "log: 272 events\nworkouts: 7\nsets: 180\nexercises: 21 active, 0 archived\n")
	require.Regexp(t, `\nElliptical Machine → DURATION · [0-9a-f-]{36}\n    last 2026-09-07 06:25:17 · 600s\n`, out)
	require.Regexp(t, `\nPull Up → BODYWEIGHT_REPS · `, out)
	require.Regexp(t, `\nTriceps Dip → BODYWEIGHT_REPS · `, out)
	require.Equal(t, 21, bytes.Count([]byte(out), []byte("\n    last 2026-")), out)
}

func TestVerifyEmptyDatabase(t *testing.T) {
	cfg := conf.Data{SQLitePath: filepath.Join(t.TempDir(), "setlog.db")}

	require.Equal(t, "log: 0 events\nworkouts: 0\nsets: 0\nexercises: 0 active, 0 archived\n", runVerify(t, cfg))
}

func TestVerifySynthetic(t *testing.T) {
	cfg := conf.Data{SQLitePath: filepath.Join(t.TempDir(), "setlog.db")}
	runImport(t, cfg, writeCSV(t, twoWorkoutsCSV), "--tz", "UTC")
	db := openDB(t, cfg)
	ids := column[string](t, db, "SELECT id FROM exercises ORDER BY name")

	var out bytes.Buffer
	require.NoError(t, verify(context.Background(), cfg, []string{"--tz", "UTC"}, &out))

	require.Equal(t, "log: 11 events\nworkouts: 2\nsets: 4\nexercises: 2 active, 0 archived\n"+
		"Bench Press → WEIGHT_REPS · "+ids[0]+"\n    last 2026-09-03 10:00:00 · 82.5kg×5\n"+
		"Dip → BODYWEIGHT_REPS · "+ids[1]+"\n    last 2026-09-03 10:00:00 · ×12\n", out.String())
}

func TestZoneOnlyArgs(t *testing.T) {
	cases := []struct {
		name string
		args []string
		want string
	}{
		{"positional", []string{"extra"}, "takes no arguments besides --tz"},
		{"unknown zone", []string{"--tz", "Mars/Olympus"}, "--tz: unknown time zone Mars/Olympus"},
		{"unknown flag", []string{"--json"}, "flag provided but not defined: -json"},
	}
	for _, tc := range cases {
		for name, verb := range map[string]func(context.Context, conf.Data, []string, io.Writer) error{
			"verify": verify, "export-csv": exportCSV,
		} {
			t.Run(name+" "+tc.name, func(t *testing.T) {
				cfg := conf.Data{SQLitePath: filepath.Join(t.TempDir(), "setlog.db")}

				err := verb(context.Background(), cfg, tc.args, io.Discard)

				require.ErrorContains(t, err, name+": ")
				require.ErrorContains(t, err, tc.want)
				require.NoFileExists(t, cfg.SQLitePath)
			})
		}
	}
}
