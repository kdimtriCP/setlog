package main

import (
	"context"
	"log/slog"
	"os"

	"github.com/go-kratos/kratos/v3"

	"github.com/kdimtricp/setlog/server/internal/biz"
	"github.com/kdimtricp/setlog/server/internal/conf"
	"github.com/kdimtricp/setlog/server/internal/data"
	"github.com/kdimtricp/setlog/server/internal/server"
	"github.com/kdimtricp/setlog/server/internal/service"
)

func main() {
	logger := slog.New(slog.NewJSONHandler(os.Stdout, &slog.HandlerOptions{Level: slog.LevelInfo}))
	slog.SetDefault(logger)

	cfg := conf.Load()

	db, err := data.Open(cfg.Data)
	if err != nil {
		slog.Error("open store", "err", err)
		os.Exit(1)
	}
	defer db.Close()

	if err := data.Migrate(context.Background(), db); err != nil {
		slog.Error("migrate", "err", err)
		os.Exit(1)
	}

	auth, err := server.Auth(cfg.Server.AuthToken)
	if err != nil {
		slog.Error("auth", "err", err)
		os.Exit(1)
	}

	statsStore := data.NewSyncStatsStore(db)
	syncSvc := service.NewSyncService(biz.NewSync(
		biz.NewEventLog(data.NewEventStore(db), service.DecodePayload),
		data.NewCursorStore(db),
		statsStore,
	))

	grpcSrv, err := server.NewGRPC(cfg.Server, auth, syncSvc, logger)
	if err != nil {
		slog.Error("grpc server", "err", err)
		os.Exit(1)
	}
	httpSrv := server.NewHTTP(cfg.Server, auth, syncSvc, service.NewStatsService(statsStore), logger)

	app := kratos.New(
		kratos.Name(cfg.Name),
		kratos.Logger(logger),
		kratos.Server(httpSrv, grpcSrv),
		kratos.StopTimeout(cfg.Server.StopTimeout),
	)
	if err := app.Run(); err != nil {
		slog.Error("exit", "err", err)
		os.Exit(1)
	}
}
