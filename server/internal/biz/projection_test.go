package biz

import (
	"context"
	"testing"

	"github.com/stretchr/testify/require"

	"github.com/kdimtricp/setlog/server/internal/model/setlog"
)

type fakeProjectionStore struct {
	events   []setlog.Event
	entities []setlog.Entity
}

func (f *fakeProjectionStore) RebuildProjections(
	_ context.Context, decode func(setlog.Event) (setlog.Entity, error),
) (int, error) {
	for _, e := range f.events {
		entity, err := decode(e)
		if err != nil {
			return 0, err
		}
		f.entities = append(f.entities, entity)
	}

	return len(f.events), nil
}

func TestRebuildDecodesThroughTheGate(t *testing.T) {
	foreign := validEvent()
	foreign.EventID = "e2"
	foreign.Payload = []byte("set-2")
	store := &fakeProjectionStore{events: []setlog.Event{validEvent(), foreign}}

	_, err := NewProjections(store, (&fakeDecoder{}).decode).Rebuild(context.Background())

	require.ErrorIs(t, err, ErrInvalidEvent)
	require.ErrorContains(t, err, "event e2: payload id set-2 is not entity_id set-1")
	require.Equal(t, []setlog.Entity{setlog.Set{ID: "set-1"}}, store.entities)
}
