package contract

import (
	"strings"
	"testing"

	"google.golang.org/genproto/googleapis/api/annotations"
	"google.golang.org/protobuf/proto"
	"google.golang.org/protobuf/reflect/protoreflect"

	setlogv1 "github.com/kdimtricp/setlog/server/api/setlog/v1"
)

var specFiles = []protoreflect.FileDescriptor{
	setlogv1.File_setlog_v1_domain_proto,
	setlogv1.File_setlog_v1_sync_proto,
	setlogv1.File_setlog_v1_snapshot_proto,
}

var specEnums = map[string]map[string]int32{
	"ExerciseKind": {
		"EXERCISE_KIND_UNSPECIFIED": 0, "EXERCISE_KIND_WEIGHT_REPS": 1,
		"EXERCISE_KIND_BODYWEIGHT_REPS": 2, "EXERCISE_KIND_WEIGHTED_BODYWEIGHT": 3,
		"EXERCISE_KIND_ASSISTED_BODYWEIGHT": 4, "EXERCISE_KIND_DURATION": 5,
		"EXERCISE_KIND_DISTANCE_DURATION": 6,
	},
	"SetType": {
		"SET_TYPE_UNSPECIFIED": 0, "SET_TYPE_NORMAL": 1,
		"SET_TYPE_WARMUP": 2, "SET_TYPE_DROP": 3, "SET_TYPE_FAILURE": 4,
	},
	"EntityKind": {
		"ENTITY_KIND_UNSPECIFIED": 0, "ENTITY_KIND_EXERCISE": 1, "ENTITY_KIND_TEMPLATE": 2,
		"ENTITY_KIND_WORKOUT": 3, "ENTITY_KIND_WORKOUT_EXERCISE": 4, "ENTITY_KIND_SET": 5,
	},
	"Op": {"OP_UNSPECIFIED": 0, "OP_UPSERT": 1, "OP_DELETE": 2},
}

func enum(t *testing.T, name string) protoreflect.EnumDescriptor {
	t.Helper()
	for _, fd := range specFiles {
		if ed := fd.Enums().ByName(protoreflect.Name(name)); ed != nil {
			return ed
		}
	}
	t.Fatalf("enum %s is not in package setlog.v1", name)
	return nil
}

func TestEnumValues(t *testing.T) {
	for name, want := range specEnums {
		t.Run(name, func(t *testing.T) {
			vals := enum(t, name).Values()
			if vals.Len() != len(want) {
				t.Fatalf("%s has %d values, spec says %d", name, vals.Len(), len(want))
			}
			for i := range vals.Len() {
				vd := vals.Get(i)
				num, ok := want[string(vd.Name())]
				if !ok {
					t.Errorf("%s.%s is not in the spec", name, vd.Name())
					continue
				}
				if int32(vd.Number()) != num {
					t.Errorf("%s.%s = %d, spec says %d", name, vd.Name(), vd.Number(), num)
				}
			}
		})
	}
}

var specFields = map[string]map[string]int32{
	"Exercise": {
		"id": 1, "name": 2, "kind": 3, "default_rest_sec": 4,
		"weight_step_kg": 5, "notes": 6, "archived": 7,
	},
	"TemplateItem": {
		"exercise_id": 1, "position": 2, "target_sets": 3, "target_reps": 4,
		"rest_sec": 5, "superset_group": 6, "notes": 7,
	},
	"Template": {"id": 1, "name": 2, "position": 3, "items": 4, "archived": 5},
	"Workout": {
		"id": 1, "name": 2, "template_id": 3, "started_at": 4,
		"finished_at": 5, "notes": 6, "hk_workout_uuid": 7,
	},
	"WorkoutExercise": {
		"id": 1, "workout_id": 2, "exercise_id": 3,
		"position": 4, "superset_group": 5, "notes": 6,
	},
	"Set": {
		"id": 1, "workout_exercise_id": 2, "position": 3, "type": 4, "weight_kg": 5,
		"reps": 6, "duration_sec": 7, "distance_m": 8, "rpe": 9, "completed_at": 10,
	},
	"Event": {
		"event_id": 1, "device_id": 2, "device_seq": 3, "server_seq": 4,
		"occurred_at": 5, "op": 6, "kind": 7, "entity_id": 8,
		"exercise": 10, "template": 11, "workout": 12, "workout_exercise": 13, "set": 14,
	},
	"LastSets":      {"exercise_id": 1, "workout_date": 2, "sets": 3},
	"WatchSnapshot": {"version": 1, "exercises": 2, "templates": 3, "last_sets": 4},
	"PushRequest":   {"device_id": 1, "events": 2},
	"PushResponse":  {"last_server_seq": 1},
	"PullRequest":   {"device_id": 1, "after_server_seq": 2, "limit": 3},
	"PullResponse":  {"events": 1, "next_after_server_seq": 2, "has_more": 3},
}

var specTimestamps = []string{
	"Workout.started_at", "Workout.finished_at", "Set.completed_at", "Event.occurred_at",
	"LastSets.workout_date",
}

func message(t *testing.T, name string) protoreflect.MessageDescriptor {
	t.Helper()
	for _, fd := range specFiles {
		if md := fd.Messages().ByName(protoreflect.Name(name)); md != nil {
			return md
		}
	}
	t.Fatalf("message %s is not in package setlog.v1", name)
	return nil
}

func TestFieldNumbers(t *testing.T) {
	for name, want := range specFields {
		t.Run(name, func(t *testing.T) {
			fields := message(t, name).Fields()
			if fields.Len() != len(want) {
				t.Fatalf("%s has %d fields, spec says %d", name, fields.Len(), len(want))
			}
			for i := range fields.Len() {
				fd := fields.Get(i)
				num, ok := want[string(fd.Name())]
				if !ok {
					t.Errorf("%s.%s is not in the spec", name, fd.Name())
					continue
				}
				if int32(fd.Number()) != num {
					t.Errorf("%s.%s = %d, spec says %d", name, fd.Name(), fd.Number(), num)
				}
			}
		})
	}
}

func TestTimestampFields(t *testing.T) {
	for _, path := range specTimestamps {
		t.Run(path, func(t *testing.T) {
			msg, field, ok := strings.Cut(path, ".")
			if !ok {
				t.Fatalf("malformed spec entry %q", path)
			}
			fd := message(t, msg).Fields().ByName(protoreflect.Name(field))
			if fd == nil {
				t.Fatalf("%s has no field %s", msg, field)
			}
			if fd.Kind() != protoreflect.MessageKind {
				t.Fatalf("%s is %s, spec says google.protobuf.Timestamp", path, fd.Kind())
			}
			if got := string(fd.Message().FullName()); got != "google.protobuf.Timestamp" {
				t.Errorf("%s is %s, spec says google.protobuf.Timestamp", path, got)
			}
		})
	}
}

func TestEventPayloadOneof(t *testing.T) {
	od := message(t, "Event").Oneofs().ByName("payload")
	if od == nil {
		t.Fatal("Event has no oneof named payload")
	}
	want := map[string]int32{
		"exercise": 10, "template": 11, "workout": 12, "workout_exercise": 13, "set": 14,
	}
	if od.Fields().Len() != len(want) {
		t.Fatalf("payload has %d members, spec says %d", od.Fields().Len(), len(want))
	}
	for i := range od.Fields().Len() {
		fd := od.Fields().Get(i)
		if num, ok := want[string(fd.Name())]; !ok || int32(fd.Number()) != num {
			t.Errorf("payload.%s = %d", fd.Name(), fd.Number())
		}
	}
}

func TestHTTPRules(t *testing.T) {
	sd := setlogv1.File_setlog_v1_sync_proto.Services().ByName("SyncService")
	if sd == nil {
		t.Fatal("sync.proto declares no SyncService")
	}
	want := map[string]string{"Push": "/v1/sync/push", "Pull": "/v1/sync/pull"}
	if sd.Methods().Len() != len(want) {
		t.Fatalf("SyncService has %d methods, spec says %d", sd.Methods().Len(), len(want))
	}
	for name, path := range want {
		t.Run(name, func(t *testing.T) {
			md := sd.Methods().ByName(protoreflect.Name(name))
			if md == nil {
				t.Fatalf("SyncService has no method %s", name)
			}
			rule, ok := proto.GetExtension(md.Options(), annotations.E_Http).(*annotations.HttpRule)
			if !ok || rule == nil {
				t.Fatalf("%s carries no google.api.http rule", name)
			}
			if got := rule.GetPost(); got != path {
				t.Errorf("%s post = %q, spec says %q", name, got, path)
			}
			if got := rule.GetBody(); got != "*" {
				t.Errorf("%s body = %q, spec says \"*\"", name, got)
			}
		})
	}
}
