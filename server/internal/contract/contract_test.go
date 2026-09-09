package contract

import (
	"testing"

	"google.golang.org/protobuf/reflect/protoreflect"

	setlogv1 "github.com/kdimtricp/setlog/server/api/setlog/v1"
)

var specFiles = []protoreflect.FileDescriptor{
	setlogv1.File_setlog_v1_domain_proto,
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
