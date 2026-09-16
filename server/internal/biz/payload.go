package biz

import (
	"fmt"

	"github.com/kdimtricp/setlog/server/internal/model/setlog"
)

type PayloadDecoder func(kind setlog.EntityKind, payload []byte) (setlog.Entity, error)

type PayloadEncoder func(entity setlog.Entity) ([]byte, error)

func decodeEntity(decode PayloadDecoder, e setlog.Event) (setlog.Entity, error) {
	entity, err := decode(e.Kind, e.Payload)
	if err != nil {
		return nil, fmt.Errorf("%w: event %s: %w", ErrInvalidEvent, e.EventID, err)
	}
	if entity.EntityID() != e.EntityID {
		return nil, fmt.Errorf("%w: event %s: payload id %s is not entity_id %s",
			ErrInvalidEvent, e.EventID, entity.EntityID(), e.EntityID)
	}

	return entity, nil
}
