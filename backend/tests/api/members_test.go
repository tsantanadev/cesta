package api_test

import (
	"net/http"
	"testing"
	"time"

	"github.com/google/uuid"

	"github.com/tsantanadev/cesta/backend/internal/testkit"
)

type memberSummary struct {
	ID          string    `json:"id"`
	DisplayName string    `json:"displayName"`
	Role        string    `json:"role"`
	JoinedAt    time.Time `json:"joinedAt"`
}

type listMembersResponse struct {
	Members    []memberSummary `json:"members"`
	MaxMembers int             `json:"maxMembers"`
}

type listSummaryWithMembers struct {
	ID                 string          `json:"id"`
	Name               string          `json:"name"`
	Role               string          `json:"role"`
	UncheckedItemCount int             `json:"uncheckedItemCount"`
	MemberCount        int             `json:"memberCount"`
	Members            []memberSummary `json:"members"`
	CreatedAt          time.Time       `json:"createdAt"`
}

func userIDOf(t *testing.T, c *testkit.Client) string {
	t.Helper()
	res := c.Get(t, "/api/me")
	res.RequireStatus(t, http.StatusOK)
	return decodeJSON[struct {
		ID string `json:"id"`
	}](t, res).ID
}

func listMembers(t *testing.T, c *testkit.Client, listID string) listMembersResponse {
	t.Helper()
	res := c.Get(t, "/api/lists/"+listID+"/members")
	res.RequireStatus(t, http.StatusOK)
	return decodeJSON[listMembersResponse](t, res)
}

func TestMembersAreListedOwnerFirstThenEditorsByJoinedAt(t *testing.T) {
	srv := testkit.NewServer(t, testkit.WithMaxMembersPerList(15))
	ana, bruno, carla := srv.As(testkit.Ana), srv.As(testkit.Bruno), srv.As(carlaIdentity)
	bruno.Patch(t, "/api/me", `{"displayName": "Bruno Lima"}`).RequireStatus(t, http.StatusOK)

	anaID, brunoID, carlaID := userIDOf(t, ana), userIDOf(t, bruno), userIDOf(t, carla)
	anaJoined := srv.Clock.Now()
	createList(t, ana, groceriesID, "Groceries")
	token := makeShareLink(t, ana, groceriesID)

	srv.Clock.Advance(time.Minute)
	carlaJoined := srv.Clock.Now()
	join(t, carla, token).RequireStatus(t, http.StatusOK)

	srv.Clock.Advance(time.Minute)
	brunoJoined := srv.Clock.Now()
	join(t, bruno, token).RequireStatus(t, http.StatusOK)

	wantMembers := []memberSummary{
		{ID: anaID, DisplayName: "Ana Souza", Role: "owner", JoinedAt: anaJoined},
		{ID: carlaID, DisplayName: "Carla", Role: "editor", JoinedAt: carlaJoined},
		{ID: brunoID, DisplayName: "Bruno Lima", Role: "editor", JoinedAt: brunoJoined},
	}

	// Both the Owner and an Editor can list the Members.
	for label, c := range map[string]*testkit.Client{"owner": ana, "editor": bruno} {
		t.Run(label, func(t *testing.T) {
			got := listMembers(t, c, groceriesID)
			if got.MaxMembers != 15 {
				t.Fatalf("maxMembers = %d, want 15", got.MaxMembers)
			}
			requireMembersEqual(t, got.Members, wantMembers)
		})
	}

	// GET /api/lists also carries members in the same order.
	res := ana.Get(t, "/api/lists")
	res.RequireStatus(t, http.StatusOK)
	gotLists := decodeJSON[struct {
		Lists []listSummaryWithMembers `json:"lists"`
	}](t, res).Lists
	if len(gotLists) != 1 || gotLists[0].MemberCount != 3 {
		t.Fatalf("lists = %+v, want 1 list with 3 members", gotLists)
	}
	requireMembersEqual(t, gotLists[0].Members, wantMembers)
}

func TestNonMembersAndDeletedListsCannotListMembers(t *testing.T) {
	srv := testkit.NewServer(t)
	ana, bruno := srv.As(testkit.Ana), srv.As(testkit.Bruno)
	createList(t, ana, groceriesID, "Groceries")

	res := bruno.Get(t, "/api/lists/"+groceriesID+"/members")
	res.RequireStatus(t, http.StatusNotFound)
	res.RequireErrorCode(t, "list_not_found")

	ana.Delete(t, "/api/lists/"+groceriesID).RequireStatus(t, http.StatusOK)

	res = ana.Get(t, "/api/lists/"+groceriesID+"/members")
	res.RequireStatus(t, http.StatusConflict)
	res.RequireErrorCode(t, "list_deleted")
}

func TestTheOwnerCanRemoveAnEditor(t *testing.T) {
	srv := testkit.NewServer(t)
	ana, bruno, carla := srv.As(testkit.Ana), srv.As(testkit.Bruno), srv.As(carlaIdentity)
	anaID, brunoID, carlaID := userIDOf(t, ana), userIDOf(t, bruno), userIDOf(t, carla)
	createList(t, ana, groceriesID, "Groceries")
	token := makeShareLink(t, ana, groceriesID)
	join(t, bruno, token).RequireStatus(t, http.StatusOK)
	join(t, carla, token).RequireStatus(t, http.StatusOK)

	res := ana.Delete(t, "/api/lists/"+groceriesID+"/members/"+brunoID)

	res.RequireStatus(t, http.StatusNoContent)
	got := listMembers(t, ana, groceriesID)
	if len(got.Members) != 2 || got.Members[0].ID != anaID || got.Members[1].ID != carlaID {
		t.Fatalf("members after removal = %+v, want Ana and Carla", got.Members)
	}
	if lists := myLists(t, ana); len(lists) != 1 || lists[0].MemberCount != 2 {
		t.Fatalf("Ana's lists = %+v, want memberCount 2", lists)
	}
	if lists := myLists(t, bruno); len(lists) != 0 {
		t.Fatalf("Bruno's lists = %+v, want none after removal", lists)
	}
	brunoMembers := bruno.Get(t, "/api/lists/"+groceriesID+"/members")
	brunoMembers.RequireStatus(t, http.StatusNotFound)
	brunoMembers.RequireErrorCode(t, "list_not_found")
	// Removing the same Editor again reports member_not_found.
	again := ana.Delete(t, "/api/lists/"+groceriesID+"/members/"+brunoID)
	again.RequireStatus(t, http.StatusNotFound)
	again.RequireErrorCode(t, "member_not_found")
}

func TestRemovingMembersEnforcesRolesAndTargets(t *testing.T) {
	srv := testkit.NewServer(t)
	ana, bruno, carla := srv.As(testkit.Ana), srv.As(testkit.Bruno), srv.As(carlaIdentity)
	anaID, brunoID, carlaID := userIDOf(t, ana), userIDOf(t, bruno), userIDOf(t, carla)
	createList(t, ana, groceriesID, "Groceries")
	token := makeShareLink(t, ana, groceriesID)
	join(t, bruno, token).RequireStatus(t, http.StatusOK)

	// Owner cannot remove self.
	self := ana.Delete(t, "/api/lists/"+groceriesID+"/members/"+anaID)
	self.RequireStatus(t, http.StatusConflict)
	self.RequireErrorCode(t, "cannot_remove_owner")

	// Owner removing someone who isn't a member gets member_not_found.
	stranger := ana.Delete(t, "/api/lists/"+groceriesID+"/members/"+carlaID)
	stranger.RequireStatus(t, http.StatusNotFound)
	stranger.RequireErrorCode(t, "member_not_found")

	unknown := ana.Delete(t, "/api/lists/"+groceriesID+"/members/"+uuid.NewString())
	unknown.RequireStatus(t, http.StatusNotFound)
	unknown.RequireErrorCode(t, "member_not_found")

	// Editor cannot remove anyone (neither self nor the Owner).
	for label, target := range map[string]string{"owner": anaID, "self": brunoID, "other": carlaID} {
		t.Run("editor removes "+label, func(t *testing.T) {
			res := bruno.Delete(t, "/api/lists/"+groceriesID+"/members/"+target)
			res.RequireStatus(t, http.StatusForbidden)
			res.RequireErrorCode(t, "not_list_owner")
		})
	}

	// Non-member gets list_not_found.
	nonMember := carla.Delete(t, "/api/lists/"+groceriesID+"/members/"+brunoID)
	nonMember.RequireStatus(t, http.StatusNotFound)
	nonMember.RequireErrorCode(t, "list_not_found")

	// Deleted list rejects removal with list_deleted.
	ana.Delete(t, "/api/lists/"+groceriesID).RequireStatus(t, http.StatusOK)
	deleted := ana.Delete(t, "/api/lists/"+groceriesID+"/members/"+brunoID)
	deleted.RequireStatus(t, http.StatusConflict)
	deleted.RequireErrorCode(t, "list_deleted")
}

func TestAnEditorCanLeaveAListAndTheOwnerCannot(t *testing.T) {
	srv := testkit.NewServer(t)
	ana, bruno, carla := srv.As(testkit.Ana), srv.As(testkit.Bruno), srv.As(carlaIdentity)
	anaID := userIDOf(t, ana)
	createList(t, ana, groceriesID, "Groceries")
	token := makeShareLink(t, ana, groceriesID)
	join(t, bruno, token).RequireStatus(t, http.StatusOK)

	// Owner cannot leave.
	ownerLeave := ana.Post(t, "/api/lists/"+groceriesID+"/leave", "")
	ownerLeave.RequireStatus(t, http.StatusConflict)
	ownerLeave.RequireErrorCode(t, "owner_cannot_leave")

	// Non-member cannot leave.
	nonMember := carla.Post(t, "/api/lists/"+groceriesID+"/leave", "")
	nonMember.RequireStatus(t, http.StatusNotFound)
	nonMember.RequireErrorCode(t, "list_not_found")

	// Editor leaves.
	res := bruno.Post(t, "/api/lists/"+groceriesID+"/leave", "")
	res.RequireStatus(t, http.StatusNoContent)
	if lists := myLists(t, bruno); len(lists) != 0 {
		t.Fatalf("Bruno's lists = %+v, want none after leaving", lists)
	}
	got := listMembers(t, ana, groceriesID)
	if len(got.Members) != 1 || got.Members[0].ID != anaID {
		t.Fatalf("members after leave = %+v, want only Ana", got.Members)
	}
	// Leaving again gets list_not_found.
	again := bruno.Post(t, "/api/lists/"+groceriesID+"/leave", "")
	again.RequireStatus(t, http.StatusNotFound)
	again.RequireErrorCode(t, "list_not_found")

	// Leaving a deleted List is rejected with list_deleted.
	join(t, carla, token).RequireStatus(t, http.StatusOK)
	ana.Delete(t, "/api/lists/"+groceriesID).RequireStatus(t, http.StatusOK)
	deleted := carla.Post(t, "/api/lists/"+groceriesID+"/leave", "")
	deleted.RequireStatus(t, http.StatusConflict)
	deleted.RequireErrorCode(t, "list_deleted")
}

func TestMemberEndpointsRequireSigningIn(t *testing.T) {
	srv := testkit.NewServer(t)
	anon := srv.Anonymous()
	path := "/api/lists/" + groceriesID

	attempts := map[string]*testkit.Response{
		"list members":  anon.Get(t, path+"/members"),
		"remove member": anon.Delete(t, path+"/members/"+uuid.NewString()),
		"leave list":    anon.Post(t, path+"/leave", ""),
	}

	for op, res := range attempts {
		t.Run(op, func(t *testing.T) {
			res.RequireStatus(t, http.StatusUnauthorized)
			res.RequireErrorCode(t, "unauthenticated")
		})
	}
}

func TestARemovedEditorPullsAListTombstoneWithReasonRemoved(t *testing.T) {
	srv := testkit.NewServer(t)
	ana, bruno := srv.As(testkit.Ana), srv.As(testkit.Bruno)
	brunoID := userIDOf(t, bruno)
	createList(t, ana, groceriesID, "Groceries")
	token := makeShareLink(t, ana, groceriesID)
	join(t, bruno, token).RequireStatus(t, http.StatusOK)
	// Pull while the List is still empty so Bruno's cursor starts at seq 0.
	emptyCursor := pullAll(t, bruno, "").Cursor

	pushOK(t, ana, createItem(groceriesID, milkID, `{"name": "Milk"}`))
	before := pullAll(t, bruno, emptyCursor)
	if len(before.Items) != 1 || before.Items[0].ID != milkID {
		t.Fatalf("Bruno's pull before removal = %+v, want Milk", before)
	}

	ana.Delete(t, "/api/lists/"+groceriesID+"/members/"+brunoID).RequireStatus(t, http.StatusNoContent)

	after := pullAll(t, bruno, before.Cursor)
	if len(after.Items) != 0 || len(after.Tombstones) != 1 ||
		after.Tombstones[0] != (tombstone{Type: "list", ID: groceriesID, Reason: "removed"}) {
		t.Fatalf("pull after removal = %+v, want list tombstone with reason removed", after)
	}
	if again := pullAll(t, bruno, after.Cursor); len(again.Tombstones) != 0 || again.Cursor != after.Cursor {
		t.Fatalf("subsequent pull = %+v, want empty and same cursor", again)
	}

	// Also verify removal of a List that had no items when Bruno pulled (cursor at seq 0).
	createList(t, ana, otherListID, "Empty")
	emptyToken := makeShareLink(t, ana, otherListID)
	join(t, bruno, emptyToken).RequireStatus(t, http.StatusOK)
	carla := srv.As(carlaIdentity)
	carlaID := userIDOf(t, carla)
	join(t, carla, emptyToken).RequireStatus(t, http.StatusOK)
	carlaBefore := pullAll(t, carla, "")

	ana.Delete(t, "/api/lists/"+otherListID+"/members/"+carlaID).RequireStatus(t, http.StatusNoContent)

	carlaAfter := pullAll(t, carla, carlaBefore.Cursor)
	if len(carlaAfter.Tombstones) != 1 ||
		carlaAfter.Tombstones[0] != (tombstone{Type: "list", ID: otherListID, Reason: "removed"}) {
		t.Fatalf("Carla's pull after removal of empty list = %+v, want removed tombstone", carlaAfter)
	}
}

func TestADepartedEditorPullsAListTombstoneWithReasonLeft(t *testing.T) {
	srv := testkit.NewServer(t)
	ana, bruno := srv.As(testkit.Ana), srv.As(testkit.Bruno)
	createList(t, ana, groceriesID, "Groceries")
	token := makeShareLink(t, ana, groceriesID)
	join(t, bruno, token).RequireStatus(t, http.StatusOK)
	pushOK(t, ana, createItem(groceriesID, milkID, `{"name": "Milk"}`))
	before := pullAll(t, bruno, "")

	bruno.Post(t, "/api/lists/"+groceriesID+"/leave", "").RequireStatus(t, http.StatusNoContent)

	after := pullAll(t, bruno, before.Cursor)
	if len(after.Items) != 0 || len(after.Tombstones) != 1 ||
		after.Tombstones[0] != (tombstone{Type: "list", ID: groceriesID, Reason: "left"}) {
		t.Fatalf("pull after leaving = %+v, want list tombstone with reason left", after)
	}
}

func TestAnInitialPullSkipsEndedMembershipTombstones(t *testing.T) {
	srv := testkit.NewServer(t)
	ana, bruno := srv.As(testkit.Ana), srv.As(testkit.Bruno)
	brunoID := userIDOf(t, bruno)
	createList(t, ana, groceriesID, "Groceries")
	createList(t, ana, otherListID, "Bakery")
	join(t, bruno, makeShareLink(t, ana, groceriesID)).RequireStatus(t, http.StatusOK)
	join(t, bruno, makeShareLink(t, ana, otherListID)).RequireStatus(t, http.StatusOK)

	ana.Delete(t, "/api/lists/"+groceriesID+"/members/"+brunoID).RequireStatus(t, http.StatusNoContent)
	bruno.Post(t, "/api/lists/"+otherListID+"/leave", "").RequireStatus(t, http.StatusNoContent)

	initial := pullAll(t, bruno, "")
	if len(initial.Items) != 0 || len(initial.Tombstones) != 0 {
		t.Fatalf("initial pull = %+v, want no items and no ended-membership tombstones", initial)
	}
	next := pullAll(t, bruno, initial.Cursor)
	if len(next.Tombstones) != 0 || next.Cursor != initial.Cursor {
		t.Fatalf("next pull after initial = %+v, want no tombstones and same cursor", next)
	}
}

func TestAPaginatedInitialPullSkipsEndedMembershipTombstones(t *testing.T) {
	srv := testkit.NewServer(t, generousRateLimits())
	ana, bruno := srv.As(testkit.Ana), srv.As(testkit.Bruno)
	brunoID := userIDOf(t, bruno)
	createList(t, ana, groceriesID, "Groceries")
	createList(t, ana, otherListID, "Bakery")
	join(t, bruno, makeShareLink(t, ana, groceriesID)).RequireStatus(t, http.StatusOK)
	join(t, bruno, makeShareLink(t, ana, otherListID)).RequireStatus(t, http.StatusOK)
	brunosList := uuid.NewString()
	createList(t, bruno, brunosList, "Mine")

	// Interleave Items on Bruno's active List with ended memberships both
	// between pages and after the last active Item.
	pushOK(t, bruno, createItem(brunosList, milkID, `{"name": "Milk"}`))
	ana.Delete(t, "/api/lists/"+groceriesID+"/members/"+brunoID).RequireStatus(t, http.StatusNoContent)
	pushOK(t, bruno, createItem(brunosList, breadID, `{"name": "Bread"}`))
	bruno.Post(t, "/api/lists/"+otherListID+"/leave", "").RequireStatus(t, http.StatusNoContent)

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

	// Next incremental pull must not surface historical ended memberships.
	next := pullAll(t, bruno, cursor)
	if len(next.Items) != 0 || len(next.Tombstones) != 0 || next.Cursor != cursor {
		t.Fatalf("incremental pull after paginated initial = %+v, want empty and same cursor", next)
	}

	// Subsequent removals after the initial pull completes are delivered normally.
	thirdList := uuid.NewString()
	createList(t, ana, thirdList, "Hardware")
	join(t, bruno, makeShareLink(t, ana, thirdList)).RequireStatus(t, http.StatusOK)
	ana.Delete(t, "/api/lists/"+thirdList+"/members/"+brunoID).RequireStatus(t, http.StatusNoContent)
	after := pullAll(t, bruno, next.Cursor)
	if len(after.Tombstones) != 1 ||
		after.Tombstones[0] != (tombstone{Type: "list", ID: thirdList, Reason: "removed"}) {
		t.Fatalf("pull after subsequent removal = %+v, want removed tombstone for Hardware", after)
	}
}

func TestARemovedOrDepartedEditorCanRejoinViaAShareLink(t *testing.T) {
	srv := testkit.NewServer(t, testkit.WithMaxMembersPerList(2))
	ana, bruno, carla := srv.As(testkit.Ana), srv.As(testkit.Bruno), srv.As(carlaIdentity)
	brunoID, carlaID := userIDOf(t, bruno), userIDOf(t, carla)
	createList(t, ana, groceriesID, "Groceries")
	pushOK(t, ana,
		createItem(groceriesID, milkID, `{"name": "Milk"}`),
		createItem(groceriesID, breadID, `{"name": "Bread", "checked": true}`),
		clearItem(breadID))
	token := makeShareLink(t, ana, groceriesID)

	// Bruno joins (list now full at 2/2), pulls, then is removed by Ana.
	join(t, bruno, token).RequireStatus(t, http.StatusOK)
	join(t, carla, token).RequireStatus(t, http.StatusConflict)
	beforeRemove := pullAll(t, bruno, "")
	ana.Delete(t, "/api/lists/"+groceriesID+"/members/"+brunoID).RequireStatus(t, http.StatusNoContent)
	removedPull := pullAll(t, bruno, beforeRemove.Cursor)
	if len(removedPull.Tombstones) != 1 || removedPull.Tombstones[0].Reason != "removed" {
		t.Fatalf("pull after removal = %+v, want removed tombstone", removedPull)
	}

	// Removing Bruno freed his spot: Carla can join, then leave.
	join(t, carla, token).RequireStatus(t, http.StatusOK)
	carla.Post(t, "/api/lists/"+groceriesID+"/leave", "").RequireStatus(t, http.StatusNoContent)

	// Bruno rejoins via the valid Share link and pulls all Items & History back whole.
	srv.Clock.Advance(time.Hour)
	rejoinedAt := srv.Clock.Now()
	join(t, bruno, token).RequireStatus(t, http.StatusOK)

	rejoinedPull := pullAll(t, bruno, removedPull.Cursor)
	if len(rejoinedPull.Items) != 1 || rejoinedPull.Items[0].ID != milkID ||
		len(rejoinedPull.History) != 1 || rejoinedPull.History[0].ItemID != breadID ||
		len(rejoinedPull.Tombstones) != 0 {
		t.Fatalf("pull after rejoin = %+v, want Milk and Bread history with no tombstones", rejoinedPull)
	}
	ms := listMembers(t, ana, groceriesID).Members
	if len(ms) != 2 || ms[1].ID != brunoID || !ms[1].JoinedAt.Equal(rejoinedAt) {
		t.Fatalf("members after rejoin = %+v, want Bruno rejoined at %v", ms, rejoinedAt)
	}

	// Carla (who left) can also rejoin once Bruno leaves.
	bruno.Post(t, "/api/lists/"+groceriesID+"/leave", "").RequireStatus(t, http.StatusNoContent)
	join(t, carla, token).RequireStatus(t, http.StatusOK)
	if ms := listMembers(t, ana, groceriesID).Members; len(ms) != 2 || ms[1].ID != carlaID {
		t.Fatalf("members after Carla rejoined = %+v, want Ana and Carla", ms)
	}
}

func TestRestoringADeletedListDoesNotRestoreRemovedOrDepartedEditors(t *testing.T) {
	srv := testkit.NewServer(t)
	ana, bruno, carla := srv.As(testkit.Ana), srv.As(testkit.Bruno), srv.As(carlaIdentity)
	brunoID := userIDOf(t, bruno)
	createList(t, ana, groceriesID, "Groceries")
	pushOK(t, ana, createItem(groceriesID, milkID, `{"name": "Milk"}`))
	token := makeShareLink(t, ana, groceriesID)
	join(t, bruno, token).RequireStatus(t, http.StatusOK)
	join(t, carla, token).RequireStatus(t, http.StatusOK)
	brunoBefore := pullAll(t, bruno, "")
	carlaBefore := pullAll(t, carla, "")

	ana.Delete(t, "/api/lists/"+groceriesID+"/members/"+brunoID).RequireStatus(t, http.StatusNoContent)
	brunoAfterRemove := pullAll(t, bruno, brunoBefore.Cursor)
	ana.Delete(t, "/api/lists/"+groceriesID).RequireStatus(t, http.StatusOK)
	carlaAfterDelete := pullAll(t, carla, carlaBefore.Cursor)
	ana.Post(t, "/api/lists/"+groceriesID+"/restore", "").RequireStatus(t, http.StatusOK)

	// Carla (still a Member) gets the List back; Bruno (removed before delete) does not.
	if lists := myLists(t, carla); len(lists) != 1 || lists[0].MemberCount != 2 {
		t.Fatalf("Carla's lists after restore = %+v, want Groceries with 2 members", lists)
	}
	if carlaPull := pullAll(t, carla, carlaAfterDelete.Cursor); len(carlaPull.Items) != 1 || carlaPull.Items[0].ID != milkID {
		t.Fatalf("Carla's pull after restore = %+v, want Milk back", carlaPull)
	}
	if lists := myLists(t, bruno); len(lists) != 0 {
		t.Fatalf("Bruno's lists after restore = %+v, want none", lists)
	}
	if brunoPull := pullAll(t, bruno, brunoAfterRemove.Cursor); len(brunoPull.Items) != 0 || len(brunoPull.Tombstones) != 0 {
		t.Fatalf("Bruno's pull after restore = %+v, want empty", brunoPull)
	}
}

func TestPullPagingOrdersItemsAndEndedMembershipTombstonesCleanly(t *testing.T) {
	srv := testkit.NewServer(t, generousRateLimits())
	ana, bruno := srv.As(testkit.Ana), srv.As(testkit.Bruno)
	brunoID := userIDOf(t, bruno)
	createList(t, ana, groceriesID, "Groceries")
	join(t, bruno, makeShareLink(t, ana, groceriesID)).RequireStatus(t, http.StatusOK)
	brunosList := uuid.NewString()
	createList(t, bruno, brunosList, "Mine")
	before := pullAll(t, bruno, "")

	// Interleave an Item on Bruno's list, removal from Groceries, and another Item on Bruno's list.
	pushOK(t, bruno, createItem(brunosList, milkID, `{"name": "Milk"}`))
	ana.Delete(t, "/api/lists/"+groceriesID+"/members/"+brunoID).RequireStatus(t, http.StatusNoContent)
	pushOK(t, bruno, createItem(brunosList, breadID, `{"name": "Bread"}`))

	var got pulled
	cursor, pages := before.Cursor, 0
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
	if pages != 3 || len(got.Items) != 2 || len(got.Tombstones) != 1 ||
		got.Tombstones[0] != (tombstone{Type: "list", ID: groceriesID, Reason: "removed"}) {
		t.Fatalf("paged pull = %+v in %d pages, want 2 items + 1 removed tombstone in 3 pages", got, pages)
	}
}

func TestPushesFromARemovedOrDepartedMemberAreRejectedWithNotAMember(t *testing.T) {
	cases := []struct {
		name string
		end  func(ana, bruno *testkit.Client, brunoID string)
	}{
		{"removed", func(ana, _ *testkit.Client, brunoID string) {
			ana.Delete(t, "/api/lists/"+groceriesID+"/members/"+brunoID).RequireStatus(t, http.StatusNoContent)
		}},
		{"left", func(_, bruno *testkit.Client, _ string) {
			bruno.Post(t, "/api/lists/"+groceriesID+"/leave", "").RequireStatus(t, http.StatusNoContent)
		}},
	}
	for _, tc := range cases {
		t.Run(tc.name, func(t *testing.T) {
			srv := testkit.NewServer(t)
			ana, bruno := srv.As(testkit.Ana), srv.As(testkit.Bruno)
			brunoID := userIDOf(t, bruno)
			createList(t, ana, groceriesID, "Groceries")
			join(t, bruno, makeShareLink(t, ana, groceriesID)).RequireStatus(t, http.StatusOK)
			pushOK(t, ana, createItem(groceriesID, milkID, `{"name": "Milk", "checked": true}`))

			tc.end(ana, bruno, brunoID)

			res := push(t, bruno,
				createItem(groceriesID, breadID, `{"name": "Bread"}`),
				updateItem(milkID, `{"name": "Oat milk"}`),
				deleteItem(milkID),
				clearItem(milkID))
			for i, r := range res {
				t.Run("mutation_"+string(rune('0'+i)), func(t *testing.T) {
					requireRejected(t, r, "not_a_member")
				})
			}
			p := pullAll(t, ana, "")
			if len(p.Items) != 1 || p.Items[0].Name != "Milk" || len(p.History) != 0 {
				t.Fatalf("Ana's pull = %+v, want Milk untouched and no history", p)
			}
		})
	}
}

func TestItemsAndHistoryStayWhenTheirAuthorLeavesAndPullMarksFormerMember(t *testing.T) {
	srv := testkit.NewServer(t)
	ana, bruno := srv.As(testkit.Ana), srv.As(testkit.Bruno)
	bruno.Patch(t, "/api/me", `{"displayName": "Bruno"}`).RequireStatus(t, http.StatusOK)
	brunoID := userIDOf(t, bruno)

	createList(t, ana, groceriesID, "Groceries")
	groceriesToken := makeShareLink(t, ana, groceriesID)
	join(t, bruno, groceriesToken).RequireStatus(t, http.StatusOK)

	// Bruno is also an active Editor on a second List to prove formerMember is per-List.
	createList(t, ana, otherListID, "Hardware")
	join(t, bruno, makeShareLink(t, ana, otherListID)).RequireStatus(t, http.StatusOK)

	eggsID := uuid.NewString()
	nailsID := uuid.NewString()
	pushOK(t, bruno,
		createItem(groceriesID, milkID, `{"name": "Milk"}`),
		createItem(otherListID, nailsID, `{"name": "Nails"}`))
	pushOK(t, ana,
		createItem(groceriesID, breadID, `{"name": "Bread"}`),
		createItem(groceriesID, eggsID, `{"name": "Eggs", "checked": true}`))
	pushOK(t, bruno,
		updateItem(breadID, `{"checked": true}`),
		clearItem(eggsID))

	// Bruno leaves Groceries (stays on Hardware).
	bruno.Post(t, "/api/lists/"+groceriesID+"/leave", "").RequireStatus(t, http.StatusNoContent)

	p := pullAll(t, ana, "")
	milk := findItem(t, p, milkID)
	if milk.AddedBy != (userRef{ID: brunoID, DisplayName: "", FormerMember: true}) {
		t.Fatalf("milk.AddedBy = %+v, want formerMember true with empty displayName", milk.AddedBy)
	}
	bread := findItem(t, p, breadID)
	if bread.AddedBy.DisplayName != "Ana Souza" || bread.AddedBy.FormerMember {
		t.Fatalf("bread.AddedBy = %+v, want Ana Souza (active)", bread.AddedBy)
	}
	if bread.CheckedBy == nil || *bread.CheckedBy != (userRef{ID: brunoID, DisplayName: "", FormerMember: true}) {
		t.Fatalf("bread.CheckedBy = %+v, want formerMember true with empty displayName", bread.CheckedBy)
	}
	if len(p.History) != 1 || p.History[0].ItemID != eggsID ||
		p.History[0].ClearedBy != (userRef{ID: brunoID, DisplayName: "", FormerMember: true}) {
		t.Fatalf("history = %+v, want Eggs clearedBy formerMember true with empty displayName", p.History)
	}
	// On Hardware, Bruno is still an active Member so his display name is shown.
	nails := findItem(t, p, nailsID)
	if nails.AddedBy != (userRef{ID: brunoID, DisplayName: "Bruno", FormerMember: false}) {
		t.Fatalf("nails.AddedBy = %+v, want active Bruno", nails.AddedBy)
	}

	// If Bruno rejoins Groceries, his display name is shown again.
	join(t, bruno, groceriesToken).RequireStatus(t, http.StatusOK)
	afterRejoin := pullAll(t, ana, "")
	milkAfter := findItem(t, afterRejoin, milkID)
	if milkAfter.AddedBy != (userRef{ID: brunoID, DisplayName: "Bruno", FormerMember: false}) {
		t.Fatalf("milk.AddedBy after rejoin = %+v, want active Bruno", milkAfter.AddedBy)
	}
}

func TestAnIncrementalPullMarksItemsAlreadyHeldWhenTheirAuthorLeavesIsRemovedOrRejoins(t *testing.T) {
	srv := testkit.NewServer(t)
	ana, bruno, carla := srv.As(testkit.Ana), srv.As(testkit.Bruno), srv.As(carlaIdentity)
	bruno.Patch(t, "/api/me", `{"displayName": "Bruno"}`).RequireStatus(t, http.StatusOK)
	carla.Patch(t, "/api/me", `{"displayName": "Carla"}`).RequireStatus(t, http.StatusOK)
	brunoID, carlaID := userIDOf(t, bruno), userIDOf(t, carla)
	createList(t, ana, groceriesID, "Groceries")
	token := makeShareLink(t, ana, groceriesID)
	join(t, bruno, token).RequireStatus(t, http.StatusOK)
	join(t, carla, token).RequireStatus(t, http.StatusOK)
	eggsID := uuid.NewString()
	pushOK(t, ana, createItem(groceriesID, breadID, `{"name": "Bread"}`))
	pushOK(t, bruno,
		createItem(groceriesID, milkID, `{"name": "Milk"}`),
		createItem(groceriesID, eggsID, `{"name": "Eggs", "checked": true}`),
		clearItem(eggsID))
	pushOK(t, carla, updateItem(breadID, `{"checked": true}`))
	// Ana's device already holds every Item and history entry.
	before := pullAll(t, ana, "")

	bruno.Post(t, "/api/lists/"+groceriesID+"/leave", "").RequireStatus(t, http.StatusNoContent)
	ana.Delete(t, "/api/lists/"+groceriesID+"/members/"+carlaID).RequireStatus(t, http.StatusNoContent)

	ended := pullAll(t, ana, before.Cursor)
	former := func(id string) userRef { return userRef{ID: id, DisplayName: "", FormerMember: true} }
	if milk := findItem(t, ended, milkID); milk.AddedBy != former(brunoID) {
		t.Fatalf("milk.AddedBy after Bruno left = %+v, want former member", milk.AddedBy)
	}
	if bread := findItem(t, ended, breadID); bread.CheckedBy == nil || *bread.CheckedBy != former(carlaID) {
		t.Fatalf("bread.CheckedBy after Carla was removed = %+v, want former member", bread.CheckedBy)
	}
	if len(ended.History) != 1 || ended.History[0].ClearedBy != former(brunoID) {
		t.Fatalf("history after Bruno left = %+v, want Eggs cleared by a former member", ended.History)
	}

	join(t, bruno, token).RequireStatus(t, http.StatusOK)
	rejoined := pullAll(t, ana, ended.Cursor)
	if milk := findItem(t, rejoined, milkID); milk.AddedBy != (userRef{ID: brunoID, DisplayName: "Bruno"}) {
		t.Fatalf("milk.AddedBy after Bruno rejoined = %+v, want active Bruno", milk.AddedBy)
	}
	if len(rejoined.History) != 1 || rejoined.History[0].ClearedBy != (userRef{ID: brunoID, DisplayName: "Bruno"}) {
		t.Fatalf("history after Bruno rejoined = %+v, want Eggs cleared by active Bruno", rejoined.History)
	}
	if hasItem(rejoined, breadID) {
		t.Fatalf("pull after Bruno rejoined = %+v, want Bread (not Bruno's) unchanged", rejoined)
	}
}

func hasItem(p pulled, id string) bool {
	for _, it := range p.Items {
		if it.ID == id {
			return true
		}
	}
	return false
}

func requireMembersEqual(t *testing.T, got, want []memberSummary) {
	t.Helper()
	if len(got) != len(want) {
		t.Fatalf("members = %+v, want %+v", got, want)
	}
	for i := range want {
		if got[i].ID != want[i].ID || got[i].DisplayName != want[i].DisplayName ||
			got[i].Role != want[i].Role || !got[i].JoinedAt.Equal(want[i].JoinedAt) {
			t.Fatalf("member[%d] = %+v, want %+v", i, got[i], want[i])
		}
	}
}
