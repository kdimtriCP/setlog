package setlog

type TemplateItem struct {
	ExerciseID    string
	Position      int32
	TargetSets    int32
	TargetReps    int32
	RestSec       int32
	SupersetGroup int32
	Notes         string
}

type Template struct {
	ID       string
	Name     string
	Position int32
	Items    []TemplateItem
	Archived bool
}

func (t Template) EntityID() string {
	return t.ID
}
