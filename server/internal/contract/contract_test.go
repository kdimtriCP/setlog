package contract

import (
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
	"ActivityKind": {
		"ACTIVITY_KIND_UNSPECIFIED": 0, "ACTIVITY_KIND_RUNNING": 1, "ACTIVITY_KIND_WALKING": 2,
		"ACTIVITY_KIND_HIKING": 3, "ACTIVITY_KIND_CYCLING": 4, "ACTIVITY_KIND_YOGA": 5,
		"ACTIVITY_KIND_PILATES": 6, "ACTIVITY_KIND_STRETCHING": 7, "ACTIVITY_KIND_MEDITATION": 8,
		"ACTIVITY_KIND_SWIMMING": 9, "ACTIVITY_KIND_HIIT": 10, "ACTIVITY_KIND_DANCE": 11,
		"ACTIVITY_KIND_OTHER": 12,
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

// specField is a field's full wire shape per spec §5.2: its number, scalar/message/enum
// kind, repeated-ness, and — for message and enum fields — the referenced full type name.
type specField struct {
	num      int32
	kind     string
	repeated bool
	typeName string
}

var specFields = map[string]map[string]specField{
	"Exercise": {
		"id":               {num: 1, kind: "string"},
		"name":             {num: 2, kind: "string"},
		"kind":             {num: 3, kind: "enum", typeName: "setlog.v1.ExerciseKind"},
		"default_rest_sec": {num: 4, kind: "int32"},
		"weight_step_kg":   {num: 5, kind: "double"},
		"notes":            {num: 6, kind: "string"},
		"archived":         {num: 7, kind: "bool"},
	},
	"TemplateItem": {
		"exercise_id":    {num: 1, kind: "string"},
		"position":       {num: 2, kind: "int32"},
		"target_sets":    {num: 3, kind: "int32"},
		"target_reps":    {num: 4, kind: "int32"},
		"rest_sec":       {num: 5, kind: "int32"},
		"superset_group": {num: 6, kind: "int32"},
		"notes":          {num: 7, kind: "string"},
		"sets":           {num: 8, kind: "message", repeated: true, typeName: "setlog.v1.TemplateSet"},
	},
	"TemplateSet": {
		"type":         {num: 1, kind: "enum", typeName: "setlog.v1.SetType"},
		"weight_kg":    {num: 2, kind: "double"},
		"reps":         {num: 3, kind: "int32"},
		"duration_sec": {num: 4, kind: "int32"},
		"distance_m":   {num: 5, kind: "double"},
	},
	"Template": {
		"id":       {num: 1, kind: "string"},
		"name":     {num: 2, kind: "string"},
		"position": {num: 3, kind: "int32"},
		"items":    {num: 4, kind: "message", repeated: true, typeName: "setlog.v1.TemplateItem"},
		"archived": {num: 5, kind: "bool"},
	},
	"Workout": {
		"id":              {num: 1, kind: "string"},
		"name":            {num: 2, kind: "string"},
		"template_id":     {num: 3, kind: "string"},
		"started_at":      {num: 4, kind: "message", typeName: "google.protobuf.Timestamp"},
		"finished_at":     {num: 5, kind: "message", typeName: "google.protobuf.Timestamp"},
		"notes":           {num: 6, kind: "string"},
		"hk_workout_uuid": {num: 7, kind: "string"},
		"activity":        {num: 8, kind: "enum", typeName: "setlog.v1.ActivityKind"},
		"distance_m":      {num: 9, kind: "double"},
		"source":          {num: 10, kind: "string"},
	},
	"WorkoutExercise": {
		"id":             {num: 1, kind: "string"},
		"workout_id":     {num: 2, kind: "string"},
		"exercise_id":    {num: 3, kind: "string"},
		"position":       {num: 4, kind: "int32"},
		"superset_group": {num: 5, kind: "int32"},
		"notes":          {num: 6, kind: "string"},
	},
	"Set": {
		"id":                  {num: 1, kind: "string"},
		"workout_exercise_id": {num: 2, kind: "string"},
		"position":            {num: 3, kind: "int32"},
		"type":                {num: 4, kind: "enum", typeName: "setlog.v1.SetType"},
		"weight_kg":           {num: 5, kind: "double"},
		"reps":                {num: 6, kind: "int32"},
		"duration_sec":        {num: 7, kind: "int32"},
		"distance_m":          {num: 8, kind: "double"},
		"rpe":                 {num: 9, kind: "double"},
		"completed_at":        {num: 10, kind: "message", typeName: "google.protobuf.Timestamp"},
	},
	"Event": {
		"event_id":         {num: 1, kind: "string"},
		"device_id":        {num: 2, kind: "string"},
		"device_seq":       {num: 3, kind: "int64"},
		"server_seq":       {num: 4, kind: "int64"},
		"occurred_at":      {num: 5, kind: "message", typeName: "google.protobuf.Timestamp"},
		"op":               {num: 6, kind: "enum", typeName: "setlog.v1.Op"},
		"kind":             {num: 7, kind: "enum", typeName: "setlog.v1.EntityKind"},
		"entity_id":        {num: 8, kind: "string"},
		"exercise":         {num: 10, kind: "message", typeName: "setlog.v1.Exercise"},
		"template":         {num: 11, kind: "message", typeName: "setlog.v1.Template"},
		"workout":          {num: 12, kind: "message", typeName: "setlog.v1.Workout"},
		"workout_exercise": {num: 13, kind: "message", typeName: "setlog.v1.WorkoutExercise"},
		"set":              {num: 14, kind: "message", typeName: "setlog.v1.Set"},
	},
	"LastSets": {
		"exercise_id":  {num: 1, kind: "string"},
		"workout_date": {num: 2, kind: "message", typeName: "google.protobuf.Timestamp"},
		"sets":         {num: 3, kind: "message", repeated: true, typeName: "setlog.v1.Set"},
	},
	"WatchSnapshot": {
		"version":   {num: 1, kind: "int64"},
		"exercises": {num: 2, kind: "message", repeated: true, typeName: "setlog.v1.Exercise"},
		"templates": {num: 3, kind: "message", repeated: true, typeName: "setlog.v1.Template"},
		"last_sets": {num: 4, kind: "message", repeated: true, typeName: "setlog.v1.LastSets"},
	},
	"PushRequest": {
		"device_id": {num: 1, kind: "string"},
		"events":    {num: 2, kind: "message", repeated: true, typeName: "setlog.v1.Event"},
	},
	"PushResponse": {
		"last_server_seq": {num: 1, kind: "int64"},
	},
	"PullRequest": {
		"device_id":        {num: 1, kind: "string"},
		"after_server_seq": {num: 2, kind: "int64"},
		"limit":            {num: 3, kind: "int32"},
	},
	"PullResponse": {
		"events":                {num: 1, kind: "message", repeated: true, typeName: "setlog.v1.Event"},
		"next_after_server_seq": {num: 2, kind: "int64"},
		"has_more":              {num: 3, kind: "bool"},
	},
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

func checkField(t *testing.T, msg string, fd protoreflect.FieldDescriptor, want specField) {
	t.Helper()
	name := string(fd.Name())
	if int32(fd.Number()) != want.num {
		t.Errorf("%s.%s = %d, spec says %d", msg, name, fd.Number(), want.num)
	}
	if got := fd.Kind().String(); got != want.kind {
		t.Errorf("%s.%s is %s, spec says %s", msg, name, got, want.kind)
	}
	if repeated := fd.Cardinality() == protoreflect.Repeated; repeated != want.repeated {
		t.Errorf("%s.%s repeated = %v, spec says %v", msg, name, repeated, want.repeated)
	}
	got := ""
	switch fd.Kind() {
	case protoreflect.MessageKind:
		got = string(fd.Message().FullName())
	case protoreflect.EnumKind:
		got = string(fd.Enum().FullName())
	}
	if got != want.typeName {
		t.Errorf("%s.%s type = %q, spec says %q", msg, name, got, want.typeName)
	}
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
				spec, ok := want[string(fd.Name())]
				if !ok {
					t.Errorf("%s.%s is not in the spec", name, fd.Name())
					continue
				}
				checkField(t, name, fd, spec)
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
