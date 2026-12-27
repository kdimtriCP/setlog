package contract

import (
	"context"
	"testing"

	"github.com/stretchr/testify/require"
	"google.golang.org/protobuf/proto"

	setlogv1 "github.com/kdimtricp/setlog/server/api/setlog/v1"
)

func TestTemplateSetsPushProjectPull(t *testing.T) {
	db := openDatabase(t)
	sent := upsert(1, at(1), template(1, "Day A", itemWithSets(), item(2, 2)))

	push(t, db, []*setlogv1.Event{sent})

	rows, err := db.Query(`SELECT item_ord, ord, type, weight_kg, reps, duration_sec, distance_m
FROM template_item_sets WHERE template_id = ? ORDER BY item_ord, ord`, templateID(1))
	require.NoError(t, err)
	defer rows.Close()
	type row struct {
		itemOrd, ord, typ int
		kg                float64
		reps, durationSec int
		distanceM         float64
	}
	var got []row
	for rows.Next() {
		var r row
		require.NoError(t, rows.Scan(&r.itemOrd, &r.ord, &r.typ, &r.kg, &r.reps, &r.durationSec, &r.distanceM))
		got = append(got, r)
	}
	require.NoError(t, rows.Err())
	require.Equal(t, []row{
		{0, 0, 2, 40, 10, 0, 0},
		{0, 1, 1, 62.5, 8, 0, 0},
		{0, 2, 1, 0, 0, 600, 2000.5},
	}, got)

	page, err := syncService(db).Pull(context.Background(), &setlogv1.PullRequest{Limit: 10})
	require.NoError(t, err)
	require.Len(t, page.GetEvents(), 1)
	require.True(t, proto.Equal(sent.GetTemplate(), page.GetEvents()[0].GetTemplate()))
	require.Len(t, page.GetEvents()[0].GetTemplate().GetItems()[0].GetSets(), 3)
	require.Empty(t, page.GetEvents()[0].GetTemplate().GetItems()[1].GetSets())
}
