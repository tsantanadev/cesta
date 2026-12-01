package api_test

import (
	"context"
	"errors"
	"net/http"
	"sync/atomic"
	"testing"
	"time"

	"github.com/google/uuid"

	"github.com/tsantanadev/cesta/backend/internal/platform/auth"
	"github.com/tsantanadev/cesta/backend/internal/testkit"
)

type failingUserDeleter struct {
	fail atomic.Bool
}

func (d *failingUserDeleter) DeleteUser(_ context.Context, _ string) error {
	if d.fail.Load() {
		return errors.New("firebase unavailable")
	}
	return nil
}

var _ auth.UserDeleter = (*failingUserDeleter)(nil)

func TestDeletingAccountRequiresSigningIn(t *testing.T) {
	srv := testkit.NewServer(t)

	res := srv.Anonymous().Delete(t, "/api/me")

	res.RequireStatus(t, http.StatusUnauthorized)
	res.RequireErrorCode(t, "unauthenticated")
}

func TestDeletingAnAccountWithZeroOwnedListsRevokesTheTokenAndBlocksCachedJWTs(t *testing.T) {
	srv := testkit.NewServer(t)
	ana := srv.As(testkit.Ana)
	ana.Get(t, "/api/me").RequireStatus(t, http.StatusOK)

	res := ana.Delete(t, "/api/me")

	res.RequireStatus(t, http.StatusNoContent)

	// The revoked token no longer maps to a User.
	after := ana.Get(t, "/api/me")
	after.RequireStatus(t, http.StatusUnauthorized)
	after.RequireErrorCode(t, "unauthenticated")

	// Even a cached, still-verifying JWT for the deleted subject is rejected
	// and cannot auto-recreate the User.
	cached := srv.As(testkit.Ana).Get(t, "/api/me")
	cached.RequireStatus(t, http.StatusUnauthorized)
	cached.RequireErrorCode(t, "unauthenticated")
}

func TestDeletingAnAccountFailsSafelyWhenTheIdentityProviderFails(t *testing.T) {
	deleter := &failingUserDeleter{}
	deleter.fail.Store(true)
	srv := testkit.NewServer(t, testkit.WithUserDeleter(deleter))
	ana := srv.As(testkit.Ana)
	createList(t, ana, groceriesID, "Groceries")

	failed := ana.Delete(t, "/api/me")

	failed.RequireStatus(t, http.StatusInternalServerError)
	failed.RequireErrorCode(t, "internal")

	// Postgres was not modified: Ana and her List are still intact.
	ana.Get(t, "/api/me").RequireStatus(t, http.StatusOK)
	if lists := myLists(t, ana); len(lists) != 1 || lists[0].ID != groceriesID {
		t.Fatalf("Ana's Lists after failed delete = %+v, want Groceries intact", lists)
	}

	// Once the provider recovers, retrying succeeds.
	deleter.fail.Store(false)
	ana.Delete(t, "/api/me").RequireStatus(t, http.StatusNoContent)

	// Cached token is now rejected.
	ana.Get(t, "/api/me").RequireStatus(t, http.StatusUnauthorized)
}

func TestDeletingAnOwnersAccountRemovesTheirListsForEditorsWithDeletedByOwnerTombstone(t *testing.T) {
	srv := testkit.NewServer(t)
	ana, bruno, carla := srv.As(testkit.Ana), srv.As(testkit.Bruno), srv.As(carlaIdentity)
	brunoID := userIDOf(t, bruno)

	// Ana owns Groceries (live), Pharmacy (already soft-deleted), and Hardware
	// (Bruno was already removed from it).
	createList(t, ana, groceriesID, "Groceries")
	join(t, bruno, makeShareLink(t, ana, groceriesID)).RequireStatus(t, http.StatusOK)
	join(t, carla, makeShareLink(t, ana, groceriesID)).RequireStatus(t, http.StatusOK)
	pushOK(t, ana, createItem(groceriesID, milkID, `{"name": "Milk"}`))

	pharmacyID := uuid.NewString()
	createList(t, ana, pharmacyID, "Pharmacy")
	join(t, bruno, makeShareLink(t, ana, pharmacyID)).RequireStatus(t, http.StatusOK)
	ana.Delete(t, "/api/lists/"+pharmacyID).RequireStatus(t, http.StatusOK)

	hardwareID := uuid.NewString()
	createList(t, ana, hardwareID, "Hardware")
	join(t, bruno, makeShareLink(t, ana, hardwareID)).RequireStatus(t, http.StatusOK)
	ana.Delete(t, "/api/lists/"+hardwareID+"/members/"+brunoID).RequireStatus(t, http.StatusNoContent)

	brunoBefore := pullAll(t, bruno, "")
	carlaBefore := pullAll(t, carla, "")

	ana.Delete(t, "/api/me").RequireStatus(t, http.StatusNoContent)

	// Groceries is gone from both Editors' GET /api/lists.
	if lists := myLists(t, bruno); len(lists) != 0 {
		t.Fatalf("Bruno's lists after Owner deletion = %+v, want none", lists)
	}
	if lists := myLists(t, carla); len(lists) != 0 {
		t.Fatalf("Carla's lists after Owner deletion = %+v, want none", lists)
	}

	// Incremental pull delivers deleted_by_owner for Groceries (and nothing
	// spurious for already soft-deleted Pharmacy or already-removed Hardware).
	want := tombstone{Type: "list", ID: groceriesID, Reason: "deleted_by_owner"}
	for label, pair := range map[string]struct {
		c      *testkit.Client
		cursor string
	}{
		"bruno": {bruno, brunoBefore.Cursor},
		"carla": {carla, carlaBefore.Cursor},
	} {
		t.Run(label, func(t *testing.T) {
			after := pullAll(t, pair.c, pair.cursor)
			if len(after.Items) != 0 || len(after.Tombstones) != 1 || after.Tombstones[0] != want {
				t.Fatalf("pull after Owner account deletion = %+v, want [%+v]", after, want)
			}
			again := pullAll(t, pair.c, after.Cursor)
			if len(again.Tombstones) != 0 || again.Cursor != after.Cursor {
				t.Fatalf("second pull = %+v, want empty and same cursor", again)
			}
		})
	}

	// Later pushes targeting Groceries are rejected with list_deleted.
	res := push(t, bruno,
		createItem(groceriesID, breadID, `{"name": "Bread"}`),
		mutation{typ: "item_update", entity: milkID, list: groceriesID, fields: `{"checked": true}`},
	)
	requireRejected(t, res[0], "list_deleted")
	requireRejected(t, res[1], "list_deleted")
}

func TestOfflineEditorStillReceivesTombstoneWhenOwnerSoftDeletesListThenDeletesAccount(t *testing.T) {
	srv := testkit.NewServer(t)
	ana, bruno, carla := srv.As(testkit.Ana), srv.As(testkit.Bruno), srv.As(carlaIdentity)

	pharmacyID := uuid.NewString()
	createList(t, ana, pharmacyID, "Pharmacy")
	join(t, bruno, makeShareLink(t, ana, pharmacyID)).RequireStatus(t, http.StatusOK)
	join(t, carla, makeShareLink(t, ana, pharmacyID)).RequireStatus(t, http.StatusOK)
	pushOK(t, ana, createItem(pharmacyID, milkID, `{"name": "Milk"}`))

	// Both Editors sync while Pharmacy is live.
	brunoBefore := pullAll(t, bruno, "")
	carlaBefore := pullAll(t, carla, "")

	// Ana soft-deletes Pharmacy while Bruno is offline; Carla pulls and already
	// sees the deleted_by_owner tombstone before Ana deletes her account.
	ana.Delete(t, "/api/lists/"+pharmacyID).RequireStatus(t, http.StatusOK)

	want := tombstone{Type: "list", ID: pharmacyID, Reason: "deleted_by_owner"}
	carlaAfterSoftDelete := pullAll(t, carla, carlaBefore.Cursor)
	if len(carlaAfterSoftDelete.Tombstones) != 1 || carlaAfterSoftDelete.Tombstones[0] != want {
		t.Fatalf("Carla pull after soft delete = %+v, want [%+v]", carlaAfterSoftDelete, want)
	}

	// Ana now deletes her account while Bruno is still offline.
	ana.Delete(t, "/api/me").RequireStatus(t, http.StatusNoContent)

	// Bruno comes back online and STILL receives deleted_by_owner for Pharmacy.
	brunoAfter := pullAll(t, bruno, brunoBefore.Cursor)
	if len(brunoAfter.Items) != 0 || len(brunoAfter.Tombstones) != 1 || brunoAfter.Tombstones[0] != want {
		t.Fatalf("offline Editor pull after soft-delete + account deletion = %+v, want [%+v]", brunoAfter, want)
	}
	brunoAgain := pullAll(t, bruno, brunoAfter.Cursor)
	if len(brunoAgain.Tombstones) != 0 || brunoAgain.Cursor != brunoAfter.Cursor {
		t.Fatalf("Bruno second pull = %+v, want empty and same cursor", brunoAgain)
	}

	// Pushes from Bruno targeting Pharmacy are rejected with list_deleted.
	res := push(t, bruno,
		createItem(pharmacyID, breadID, `{"name": "Bread"}`),
		mutation{typ: "item_update", entity: milkID, list: pharmacyID, fields: `{"checked": true}`},
	)
	requireRejected(t, res[0], "list_deleted")
	requireRejected(t, res[1], "list_deleted")

	// Carla already pulled past Pharmacy's visible_seq before account deletion,
	// so she does NOT receive a duplicate tombstone.
	carlaAfterAccountDelete := pullAll(t, carla, carlaAfterSoftDelete.Cursor)
	if len(carlaAfterAccountDelete.Tombstones) != 0 || carlaAfterAccountDelete.Cursor != carlaAfterSoftDelete.Cursor {
		t.Fatalf("Carla pull after account deletion = %+v, want no duplicate tombstone", carlaAfterAccountDelete)
	}
}

func TestAnInitialPullAfterOwnerAccountDeletionSkipsStaleDeletedByOwnerTombstones(t *testing.T) {
	srv := testkit.NewServer(t, generousRateLimits())
	ana, bruno := srv.As(testkit.Ana), srv.As(testkit.Bruno)

	createList(t, ana, groceriesID, "Groceries")
	join(t, bruno, makeShareLink(t, ana, groceriesID)).RequireStatus(t, http.StatusOK)

	// Bruno also owns a List with two Items so we exercise a paginated initial pull.
	brunosList := uuid.NewString()
	createList(t, bruno, brunosList, "Mine")
	pushOK(t, bruno, createItem(brunosList, milkID, `{"name": "Milk"}`))

	ana.Delete(t, "/api/me").RequireStatus(t, http.StatusNoContent)

	pushOK(t, bruno, createItem(brunosList, breadID, `{"name": "Bread"}`))

	var got pulled
	cursor, pages := "", 0
	for {
		p := pullPage(t, bruno, cursor, 1)
		pages++
		got.Items = append(got.Items, p.Items...)
		got.Tombstones = append(got.Tombstones, p.Tombstones...)
		cursor = p.Cursor
		if !p.HasMore {
			break
		}
	}
	if pages != 2 || len(got.Items) != 2 || len(got.Tombstones) != 0 {
		t.Fatalf("paginated initial pull = %+v in %d pages, want 2 items and 0 tombstones in 2 pages", got, pages)
	}

	next := pullAll(t, bruno, cursor)
	if len(next.Items) != 0 || len(next.Tombstones) != 0 || next.Cursor != cursor {
		t.Fatalf("incremental pull after initial = %+v, want empty and same cursor", next)
	}
}

func TestSoftDeletingAListEmitsDeletedForOwnerAndDeletedByOwnerForEditors(t *testing.T) {
	srv := testkit.NewServer(t)
	ana, bruno := srv.As(testkit.Ana), srv.As(testkit.Bruno)
	createList(t, ana, groceriesID, "Groceries")
	join(t, bruno, makeShareLink(t, ana, groceriesID)).RequireStatus(t, http.StatusOK)
	pushOK(t, ana, createItem(groceriesID, milkID, `{"name": "Milk"}`))
	anaBefore := pullAll(t, ana, "")
	brunoBefore := pullAll(t, bruno, "")

	ana.Delete(t, "/api/lists/"+groceriesID).RequireStatus(t, http.StatusOK)

	anaAfter := pullAll(t, ana, anaBefore.Cursor)
	wantOwner := tombstone{Type: "list", ID: groceriesID, Reason: "deleted"}
	if len(anaAfter.Tombstones) != 1 || anaAfter.Tombstones[0] != wantOwner {
		t.Fatalf("Owner pull after soft delete = %+v, want [%+v]", anaAfter, wantOwner)
	}

	brunoAfter := pullAll(t, bruno, brunoBefore.Cursor)
	wantEditor := tombstone{Type: "list", ID: groceriesID, Reason: "deleted_by_owner"}
	if len(brunoAfter.Tombstones) != 1 || brunoAfter.Tombstones[0] != wantEditor {
		t.Fatalf("Editor pull after soft delete = %+v, want [%+v]", brunoAfter, wantEditor)
	}
}

func TestDeletedUsersItemsAndHistoryOnOtherListsBecomeFormerMemberOnIncrementalAndInitialPulls(t *testing.T) {
	srv := testkit.NewServer(t)
	ana, bruno := srv.As(testkit.Ana), srv.As(testkit.Bruno)
	bruno.Patch(t, "/api/me", `{"displayName": "Bruno Lima"}`).RequireStatus(t, http.StatusOK)
	anaID, brunoID := userIDOf(t, ana), userIDOf(t, bruno)

	createList(t, ana, groceriesID, "Groceries")
	join(t, bruno, makeShareLink(t, ana, groceriesID)).RequireStatus(t, http.StatusOK)

	// Bruno adds Milk, checks Ana's Bread, and clears Coffee into Item history.
	coffeeID := uuid.NewString()
	pushOK(t, bruno, createItem(groceriesID, milkID, `{"name": "Milk"}`))
	pushOK(t, ana, createItem(groceriesID, breadID, `{"name": "Bread"}`))
	pushOK(t, bruno,
		updateItem(breadID, `{"checked": true}`),
		createItem(groceriesID, coffeeID, `{"name": "Coffee", "checked": true}`),
		clearItem(coffeeID),
	)

	before := pullAll(t, ana, "")

	bruno.Delete(t, "/api/me").RequireStatus(t, http.StatusNoContent)

	// Bruno is no longer a Member of Groceries.
	members := listMembers(t, ana, groceriesID).Members
	if len(members) != 1 || members[0].ID != anaID {
		t.Fatalf("members after Bruno deleted account = %+v, want only Ana", members)
	}

	wantFormer := userRef{ID: brunoID, DisplayName: "", FormerMember: true}
	wantAna := userRef{ID: anaID, DisplayName: "Ana Souza"}
	checkPull := func(t *testing.T, label string, p pulled) {
		t.Helper()
		milk := findItem(t, p, milkID)
		if milk.AddedBy != wantFormer {
			t.Fatalf("%s: Milk.AddedBy = %+v, want %+v", label, milk.AddedBy, wantFormer)
		}
		bread := findItem(t, p, breadID)
		if bread.AddedBy != wantAna || bread.CheckedBy == nil || *bread.CheckedBy != wantFormer {
			t.Fatalf("%s: Bread = %+v, want AddedBy Ana and CheckedBy %+v", label, bread, wantFormer)
		}
		var coffee *historyEntry
		for i := range p.History {
			if p.History[i].ItemID == coffeeID {
				coffee = &p.History[i]
				break
			}
		}
		if coffee == nil || coffee.ClearedBy != wantFormer {
			t.Fatalf("%s: Coffee history = %+v (all %+v), want ClearedBy %+v", label, coffee, p.History, wantFormer)
		}
	}

	checkPull(t, "incremental", pullAll(t, ana, before.Cursor))
	checkPull(t, "initial", pullAll(t, ana, ""))
}

func TestPurgeCleansUpOldDeletedListTombstonesAndExpiredDeletedSubjects(t *testing.T) {
	srv := testkit.NewServer(t)
	ana, bruno := srv.As(testkit.Ana), srv.As(testkit.Bruno)
	createList(t, ana, groceriesID, "Groceries")
	join(t, bruno, makeShareLink(t, ana, groceriesID)).RequireStatus(t, http.StatusOK)
	brunoBefore := pullAll(t, bruno, "")

	ana.Delete(t, "/api/me").RequireStatus(t, http.StatusNoContent)

	// After 30 minutes, Purge keeps both the active deleted-subject guard and
	// the recent deleted-list tombstone.
	srv.Clock.Advance(30 * time.Minute)
	if purged := srv.RunPurge(t); purged != 0 {
		t.Fatalf("purge at 30m removed %d Lists, want 0", purged)
	}
	srv.As(testkit.Ana).Get(t, "/api/me").RequireStatus(t, http.StatusUnauthorized)
	requireRejected(t, push(t, bruno, createItem(groceriesID, uuid.NewString(), `{"name": "Eggs"}`))[0], "list_deleted")

	// After 61 minutes, the 1h deleted_auth_subjects entry expires and Purge
	// removes it, while the 30-day deleted_list_tombstone remains.
	srv.Clock.Advance(31 * time.Minute)
	if purged := srv.RunPurge(t); purged != 0 {
		t.Fatalf("purge at 61m removed %d Lists, want 0", purged)
	}
	requireRejected(t, push(t, bruno, createItem(groceriesID, uuid.NewString(), `{"name": "Butter"}`))[0], "list_deleted")

	// After the 30-day RestoreWindow passes, Purge removes the old
	// deleted_list_tombstones row.
	srv.Clock.Advance(30 * 24 * time.Hour)
	if purged := srv.RunPurge(t); purged != 0 {
		t.Fatalf("purge at 30d removed %d Lists, want 0", purged)
	}
	requireRejected(t, push(t, bruno, createItem(groceriesID, uuid.NewString(), `{"name": "Flour"}`))[0], "list_not_found")
	if after := pullAll(t, bruno, brunoBefore.Cursor); len(after.Tombstones) != 0 {
		t.Fatalf("pull after tombstone purge = %+v, want no tombstones", after)
	}
}
