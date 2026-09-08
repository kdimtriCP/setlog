package server

import (
	"log/slog"
	"net/http"

	"github.com/go-kratos/kratos/v3/middleware/logging"
	"github.com/go-kratos/kratos/v3/middleware/recovery"
	khttp "github.com/go-kratos/kratos/v3/transport/http"

	"github.com/kdimtricp/setlog/server/internal/conf"
)

func NewHTTP(c conf.Server, logger *slog.Logger) *khttp.Server {
	srv := khttp.NewServer(
		khttp.Address(c.HTTPAddr),
		khttp.Timeout(c.RequestTimeout),
		khttp.Middleware(
			recovery.Recovery(),
			logging.Server(logger),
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
	return srv
}
