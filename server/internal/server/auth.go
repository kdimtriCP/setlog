package server

import (
	"context"
	"crypto/subtle"
	"errors"

	kerrors "github.com/go-kratos/kratos/v3/errors"
	"github.com/go-kratos/kratos/v3/middleware"
	"github.com/go-kratos/kratos/v3/transport"
)

func Auth(token string) (middleware.Middleware, error) {
	if token == "" {
		return nil, errors.New("AUTH_TOKEN is empty")
	}
	want := []byte("Bearer " + token)

	return func(next middleware.Handler) middleware.Handler {
		return func(ctx context.Context, req any) (any, error) {
			tr, ok := transport.FromServerContext(ctx)
			if !ok || subtle.ConstantTimeCompare([]byte(tr.RequestHeader().Get("authorization")), want) != 1 {
				return nil, kerrors.Unauthorized("UNAUTHENTICATED", "missing or invalid bearer token")
			}

			return next(ctx, req)
		}
	}, nil
}
