package server

import (
	"log/slog"
	"testing"
	"time"

	"github.com/stretchr/testify/require"

	"github.com/kdimtricp/setlog/server/internal/conf"
)

func TestNewHTTPSetsTimeouts(t *testing.T) {
	c := conf.Load().Server
	auth, err := Auth(testToken)
	require.NoError(t, err)
	srv := NewHTTP(c, auth, nil, nil, slog.New(slog.DiscardHandler))
	for name, got := range map[string][2]time.Duration{
		"ReadHeaderTimeout": {srv.ReadHeaderTimeout, c.ReadHeaderTimeout},
		"ReadTimeout":       {srv.ReadTimeout, c.ReadTimeout},
		"WriteTimeout":      {srv.WriteTimeout, c.WriteTimeout},
		"IdleTimeout":       {srv.IdleTimeout, c.IdleTimeout},
	} {
		if got[0] != got[1] {
			t.Errorf("%s = %v, want %v from conf", name, got[0], got[1])
		}
	}
}
