package server

import (
	"crypto/tls"
	"errors"
	"fmt"
	"log/slog"

	"github.com/go-kratos/kratos/v3/middleware"
	"github.com/go-kratos/kratos/v3/middleware/logging"
	"github.com/go-kratos/kratos/v3/middleware/recovery"
	kgrpc "github.com/go-kratos/kratos/v3/transport/grpc"

	setlogv1 "github.com/kdimtricp/setlog/server/api/setlog/v1"
	"github.com/kdimtricp/setlog/server/internal/conf"
	"github.com/kdimtricp/setlog/server/internal/service"
)

func NewGRPC(
	c conf.Server, auth middleware.Middleware, sync *service.SyncService, logger *slog.Logger,
) (*kgrpc.Server, error) {
	opts := []kgrpc.ServerOption{
		kgrpc.Address(c.GRPCAddr),
		kgrpc.Timeout(c.RequestTimeout),
		kgrpc.Middleware(
			recovery.Recovery(),
			logging.Server(logger),
			auth,
		),
	}

	switch {
	case c.TLSCertFile != "" && c.TLSKeyFile != "":
		cert, err := tls.LoadX509KeyPair(c.TLSCertFile, c.TLSKeyFile)
		if err != nil {
			return nil, fmt.Errorf("load TLS key pair: %w", err)
		}
		opts = append(opts, kgrpc.TLSConfig(&tls.Config{Certificates: []tls.Certificate{cert}}))
	case c.TLSCertFile != "":
		return nil, errors.New("TLS_CERT_FILE is set, TLS_KEY_FILE is not")
	case c.TLSKeyFile != "":
		return nil, errors.New("TLS_KEY_FILE is set, TLS_CERT_FILE is not")
	}

	srv := kgrpc.NewServer(opts...)
	setlogv1.RegisterSyncServiceServer(srv, sync)

	return srv, nil
}
