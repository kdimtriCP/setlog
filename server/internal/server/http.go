package server

import (
	"log/slog"
	"net/http"

	"github.com/go-kratos/kratos/v3/middleware"
	"github.com/go-kratos/kratos/v3/middleware/logging"
	"github.com/go-kratos/kratos/v3/middleware/recovery"
	khttp "github.com/go-kratos/kratos/v3/transport/http"

	setlogv1 "github.com/kdimtricp/setlog/server/api/setlog/v1"
	"github.com/kdimtricp/setlog/server/internal/conf"
	"github.com/kdimtricp/setlog/server/internal/service"
)

func NewHTTP(
	c conf.Server, auth middleware.Middleware, sync *service.SyncService, stats *service.StatsService, logger *slog.Logger,
) *khttp.Server {
	srv := khttp.NewServer(
		khttp.Address(c.HTTPAddr),
		khttp.Timeout(c.RequestTimeout),
		khttp.Middleware(
			recovery.Recovery(),
			logging.Server(logger),
			auth,
		),
	)

	// kratos builds its *http.Server with Handler and TLSConfig only: every timeout
	// below is zero (no limit) unless set here. *khttp.Server embeds *http.Server,
	// so these are promoted fields. Deleting them is a Slowloris regression.
	srv.ReadHeaderTimeout = c.ReadHeaderTimeout
	srv.ReadTimeout = c.ReadTimeout
	srv.WriteTimeout = c.WriteTimeout
	srv.IdleTimeout = c.IdleTimeout

	srv.HandleFunc("/healthz", func(w http.ResponseWriter, _ *http.Request) {
		w.WriteHeader(http.StatusOK)
	})
	srv.HandleFunc("/stats", func(w http.ResponseWriter, r *http.Request) {
		w.Header().Set("Content-Type", "application/json")
		if err := stats.WriteJSON(r.Context(), w); err != nil {
			logger.ErrorContext(r.Context(), "stats", "err", err)
			http.Error(w, "internal error", http.StatusInternalServerError)
		}
	})
	setlogv1.RegisterSyncServiceHTTPServer(srv, sync)
	return srv
}
