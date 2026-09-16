package main

import (
	"context"
	"fmt"
	"log/slog"
	"os"

	"github.com/kdimtricp/setlog/server/internal/conf"
)

func main() {
	if len(os.Args) < 2 {
		usage()
	}

	verb := os.Args[1]
	cfg := conf.Load()

	var err error
	switch verb {
	case "migrate":
		err = migrate(context.Background(), cfg.Data)
	case "rebuild-projections":
		err = rebuildProjections(context.Background(), cfg.Data)
	case "import-strong":
		err = importStrong(context.Background(), cfg.Data, os.Args[2:], os.Stdout)
	default:
		usage()
	}

	if err != nil {
		slog.Error("cli", "verb", verb, "err", err)
		os.Exit(1)
	}
}

func usage() {
	fmt.Fprintln(os.Stderr, "usage: cli <migrate|rebuild-projections|import-strong <csv> [--tz zone] [--templates-from-history]>")
	os.Exit(2)
}
