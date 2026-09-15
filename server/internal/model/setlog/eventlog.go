package setlog

import (
	"fmt"
	"time"
)

type Op uint8

const (
	OpUnspecified Op = iota
	OpUpsert
	OpDelete
)

func (o Op) String() string {
	switch o {
	case OpUpsert:
		return "upsert"
	case OpDelete:
		return "delete"
	default:
		return "unspecified"
	}
}

func ParseOp(s string) (Op, error) {
	switch s {
	case "upsert":
		return OpUpsert, nil
	case "delete":
		return OpDelete, nil
	default:
		return OpUnspecified, fmt.Errorf("unknown op %q", s)
	}
}

type EntityKind uint8

const (
	KindUnspecified EntityKind = iota
	KindExercise
	KindTemplate
	KindWorkout
	KindWorkoutExercise
	KindSet
)

func (k EntityKind) String() string {
	switch k {
	case KindExercise:
		return "exercise"
	case KindTemplate:
		return "template"
	case KindWorkout:
		return "workout"
	case KindWorkoutExercise:
		return "workout_exercise"
	case KindSet:
		return "set"
	default:
		return "unspecified"
	}
}

func ParseEntityKind(s string) (EntityKind, error) {
	switch s {
	case "exercise":
		return KindExercise, nil
	case "template":
		return KindTemplate, nil
	case "workout":
		return KindWorkout, nil
	case "workout_exercise":
		return KindWorkoutExercise, nil
	case "set":
		return KindSet, nil
	default:
		return KindUnspecified, fmt.Errorf("unknown entity kind %q", s)
	}
}

type Entity interface {
	EntityID() string
}

type Event struct {
	EventID    string
	DeviceID   string
	DeviceSeq  int64
	ServerSeq  int64
	OccurredAt time.Time
	Op         Op
	Kind       EntityKind
	EntityID   string
	Payload    []byte
	Entity     Entity
}

type AppendResult struct {
	LastServerSeq int64
	Inserted      int
}

type Page struct {
	Events    []Event
	NextAfter int64
	HasMore   bool
}
