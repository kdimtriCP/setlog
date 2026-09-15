package conf

import (
	"os"
	"time"
)

type Config struct {
	Name   string
	Server Server
	Data   Data
}

type Server struct {
	HTTPAddr          string
	GRPCAddr          string
	AuthToken         string
	TLSCertFile       string
	TLSKeyFile        string
	RequestTimeout    time.Duration
	StopTimeout       time.Duration
	ReadHeaderTimeout time.Duration
	ReadTimeout       time.Duration
	WriteTimeout      time.Duration
	IdleTimeout       time.Duration
}

type Data struct {
	SQLitePath string
}

func Load() Config {
	return Config{
		Name: env("APP_NAME", "app"),
		Server: Server{
			HTTPAddr:          env("HTTP_ADDR", "127.0.0.1:8080"),
			GRPCAddr:          env("GRPC_ADDR", ":9090"),
			AuthToken:         env("AUTH_TOKEN", ""),
			TLSCertFile:       env("TLS_CERT_FILE", ""),
			TLSKeyFile:        env("TLS_KEY_FILE", ""),
			RequestTimeout:    dur("REQUEST_TIMEOUT", 5*time.Second),
			StopTimeout:       dur("STOP_TIMEOUT", 15*time.Second),
			ReadHeaderTimeout: dur("READ_HEADER_TIMEOUT", 5*time.Second),
			ReadTimeout:       dur("READ_TIMEOUT", 15*time.Second),
			WriteTimeout:      dur("WRITE_TIMEOUT", 10*time.Second),
			IdleTimeout:       dur("IDLE_TIMEOUT", 60*time.Second),
		},
		Data: Data{SQLitePath: env("SQLITE_PATH", "setlog.db")},
	}
}

func env(key, def string) string {
	if v := os.Getenv(key); v != "" {
		return v
	}
	return def
}

func dur(key string, def time.Duration) time.Duration {
	v, err := time.ParseDuration(env(key, ""))
	if err != nil {
		return def
	}
	return v
}
