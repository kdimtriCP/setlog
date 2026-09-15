package biz

import (
	"context"

	"github.com/kdimtricp/setlog/server/internal/model/setlog"
)

type ProjectionStore interface {
	RebuildProjections(ctx context.Context, decode func(setlog.Event) (setlog.Entity, error)) (int, error)
}

type Projections struct {
	store  ProjectionStore
	decode PayloadDecoder
}

func NewProjections(store ProjectionStore, decode PayloadDecoder) *Projections {
	return &Projections{store: store, decode: decode}
}

func (p *Projections) Rebuild(ctx context.Context) (int, error) {
	return p.store.RebuildProjections(ctx, func(e setlog.Event) (setlog.Entity, error) {
		return decodeEntity(p.decode, e)
	})
}
