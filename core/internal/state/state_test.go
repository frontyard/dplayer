package state

import "testing"

func TestStoreNotifiesAllOnChangeSubscribers(t *testing.T) {
	store := New()
	calls := 0
	store.OnChange(func(old, cur Snapshot) { calls++ })
	store.OnChange(func(old, cur Snapshot) { calls++ })

	store.Update(Snapshot{Position: 1})
	if calls != 2 {
		t.Fatalf("change callbacks = %d, want 2", calls)
	}
}
