package server

import (
	"context"
	"database/sql"
	"encoding/json"
	"log/slog"
	"net/http"
	"net/http/httptest"
	"testing"

	"github.com/stretchr/testify/require"
	"google.golang.org/grpc/codes"
	"google.golang.org/grpc/status"

	setlogv1 "github.com/kdimtricp/setlog/server/api/setlog/v1"
	"github.com/kdimtricp/setlog/server/internal/conf"
	"github.com/kdimtricp/setlog/server/internal/data"
	"github.com/kdimtricp/setlog/server/internal/service"
)

type statsTotals struct {
	Pushes     int64            `json:"pushes"`
	Pulls      int64            `json:"pulls"`
	Accepted   int64            `json:"accepted"`
	Duplicates int64            `json:"duplicates"`
	Rejected   map[string]int64 `json:"rejected"`
}

func getStats(t *testing.T, db *sql.DB) *httptest.ResponseRecorder {
	t.Helper()

	auth, err := Auth(testToken)
	require.NoError(t, err)
	stats := service.NewStatsService(data.NewSyncStatsStore(db))
	srv := NewHTTP(conf.Load().Server, auth, nil, stats, slog.New(slog.DiscardHandler))
	rec := httptest.NewRecorder()
	srv.ServeHTTP(rec, httptest.NewRequestWithContext(t.Context(), http.MethodGet, "/stats", nil))

	return rec
}

func totals(t *testing.T, db *sql.DB) statsTotals {
	t.Helper()

	rec := getStats(t, db)
	require.Equal(t, http.StatusOK, rec.Code)
	require.Equal(t, "application/json", rec.Header().Get("Content-Type"))
	var body struct {
		Totals statsTotals `json:"totals"`
	}
	require.NoError(t, json.Unmarshal(rec.Body.Bytes(), &body))

	return body.Totals
}

func TestStatsCountsPushOutcomes(t *testing.T) {
	db := openDB(t)
	client := newClient(t, db)
	invalid := setDelete(2, "set-2")
	invalid.Kind = 7
	undecodable := setUpsert(3, "set-3")
	undecodable.EntityId = "another-set"

	steps := []struct {
		name  string
		event *setlogv1.Event
		code  codes.Code
		want  statsTotals
	}{
		{"new", exerciseUpsert(1, "ex-1"), codes.OK, statsTotals{Pushes: 1, Accepted: 1, Rejected: map[string]int64{}}},
		{"duplicate", exerciseUpsert(1, "ex-1"), codes.OK,
			statsTotals{Pushes: 2, Accepted: 1, Duplicates: 1, Rejected: map[string]int64{}}},
		{"invalid on the wire", invalid, codes.InvalidArgument,
			statsTotals{Pushes: 3, Accepted: 1, Duplicates: 1, Rejected: map[string]int64{"INVALID_EVENT": 1}}},
		{"invalid in the domain", undecodable, codes.InvalidArgument,
			statsTotals{Pushes: 4, Accepted: 1, Duplicates: 1, Rejected: map[string]int64{"INVALID_EVENT": 2}}},
	}
	for _, step := range steps {
		_, err := client.Push(authed(t), &setlogv1.PushRequest{DeviceId: "phone-1", Events: []*setlogv1.Event{step.event}})
		require.Equal(t, step.code, status.Code(err), step.name)
		require.Equal(t, step.want, totals(t, db), step.name)
	}

	_, err := client.Pull(authed(t), &setlogv1.PullRequest{DeviceId: "phone-1"})
	require.NoError(t, err)
	require.Equal(t, int64(1), totals(t, db).Pulls)

	_, err = client.Push(context.Background(), &setlogv1.PushRequest{DeviceId: "phone-1"})
	require.Equal(t, codes.Unauthenticated, status.Code(err))
	require.Equal(t, int64(4), totals(t, db).Pushes)
}

func TestStatsRejectsWholeBatch(t *testing.T) {
	db := openDB(t)
	client := newClient(t, db)
	_, err := client.Push(authed(t), &setlogv1.PushRequest{Events: []*setlogv1.Event{setDelete(1, "set-1")}})
	require.NoError(t, err)
	invalid := setDelete(3, "set-3")
	invalid.Kind = 7

	_, err = client.Push(authed(t), &setlogv1.PushRequest{
		Events: []*setlogv1.Event{setDelete(1, "set-1"), setDelete(2, "set-2"), invalid},
	})

	require.Equal(t, codes.InvalidArgument, status.Code(err))
	require.Equal(t, statsTotals{Pushes: 2, Accepted: 1, Rejected: map[string]int64{"INVALID_EVENT": 3}}, totals(t, db))
}

func TestStatsInternalError(t *testing.T) {
	db := openDB(t)
	require.NoError(t, db.Close())

	rec := getStats(t, db)

	require.Equal(t, http.StatusInternalServerError, rec.Code)
	require.Equal(t, "internal error\n", rec.Body.String())
}
