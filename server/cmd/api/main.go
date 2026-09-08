package main

import (
	"log/slog"
	"os"

	"github.com/go-kratos/kratos/v3"

	"github.com/kdimtricp/setlog/server/internal/conf"
	"github.com/kdimtricp/setlog/server/internal/server"
)

func main() {
	logger := slog.New(slog.NewJSONHandler(os.Stdout, &slog.HandlerOptions{Level: slog.LevelInfo}))
	slog.SetDefault(logger)

	cfg := conf.Load()
	httpSrv := server.NewHTTP(cfg.Server, logger)

	app := kratos.New(
		kratos.Name(cfg.Name),
		kratos.Logger(logger),
		kratos.Server(httpSrv),
		kratos.StopTimeout(cfg.Server.StopTimeout),
	)
	if err := app.Run(); err != nil {
		slog.Error("exit", "err", err)
		os.Exit(1)
	}
}
