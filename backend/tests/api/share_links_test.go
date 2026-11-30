package api_test

import (
	"encoding/json"
	"fmt"
	"net/http"
	"strings"
	"sync"
	"testing"
	"time"

	"github.com/tsantanadev/cesta/backend/internal/platform/auth"
	"github.com/tsantanadev/cesta/backend/internal/testkit"
)

type shareLink struct {
	URL       string    `json:"url"`
	CreatedAt time.Time `json:"createdAt"`
	ExpiresAt time.Time `json:"expiresAt"`
}

type shareLinkState struct {
	Active    bool       `json:"active"`
	ExpiresAt *time.Time `json:"expiresAt"`
}

type shareLinkPreview struct {
	ListID        string  `json:"listId"`
	ListName      string  `json:"listName"`
	Owner         userRef `json:"owner"`
	AlreadyMember bool    `json:"alreadyMember"`
	State         string  `json:"state"`
}

const shareLinkBase = "https://cesta.tsantana.dev/join/"

var carlaIdentity = auth.Identity{Subject: "firebase-uid-carla", Email: "carla@example.com", Name: "Carla"}

func decodeJSON[T any](t *testing.T, res *testkit.Response) T {
	t.Helper()
	var v T
	if err := json.Unmarshal(res.Body, &v); err != nil {
		t.Fatalf("decode %T: %v\nbody: %s", v, err, res.Body)
	}
	return v
}

// makeShareLink has c make a Share link for listID and returns its token.
func makeShareLink(t *testing.T, c *testkit.Client, listID string) string {
	t.Helper()
	res := c.Post(t, "/api/lists/"+listID+"/share-link", "")
	res.RequireStatus(t, http.StatusCreated)
	link := decodeJSON[shareLink](t, res)
	token, ok := strings.CutPrefix(link.URL, shareLinkBase)
	if !ok || token == "" {
		t.Fatalf("url = %q, want %s<token>", link.URL, shareLinkBase)
	}
	return token
}

func join(t *testing.T, c *testkit.Client, token string) *testkit.Response {
	t.Helper()
	return c.Post(t, "/api/share-links/join", `{"token": "`+token+`"}`)
}

func lookup(t *testing.T, c *testkit.Client, token string) *testkit.Response {
	t.Helper()
	return c.Post(t, "/api/share-links/lookup", `{"token": "`+token+`"}`)
}

func TestTwoUsersJoinThroughTheSameShareLinkAsEditors(t *testing.T) {
	srv := testkit.NewServer(t)
	ana := srv.As(testkit.Ana)
	createList(t, ana, groceriesID, "Groceries")
	res := ana.Post(t, "/api/lists/"+groceriesID+"/share-link", "")
	res.RequireStatus(t, http.StatusCreated)
	link := decodeJSON[shareLink](t, res)
	if !link.CreatedAt.Equal(srv.Clock.Now()) || !link.ExpiresAt.Equal(srv.Clock.Now().Add(7*24*time.Hour)) {
		t.Fatalf("link = %+v, want made now and expiring in 7 days", link)
	}
	token := strings.TrimPrefix(link.URL, shareLinkBase)

	for _, who := range []auth.Identity{testkit.Bruno, carlaIdentity} {
		res := join(t, srv.As(who), token)
		res.RequireStatus(t, http.StatusOK)
		if l := decodeList(t, res); l.ID != groceriesID || l.Role != "editor" {
			t.Fatalf("%s joined %+v, want Groceries as an Editor", who.Email, l)
		}
	}

	if got := myLists(t, ana)[0].MemberCount; got != 3 {
		t.Fatalf("memberCount = %d, want 3", got)
	}
}

func TestTheLandingShowsTheListAndItsOwner(t *testing.T) {
	srv := testkit.NewServer(t)
	ana, bruno := srv.As(testkit.Ana), srv.As(testkit.Bruno)
	createList(t, ana, groceriesID, "Groceries")
	token := makeShareLink(t, ana, groceriesID)

	res := lookup(t, bruno, token)

	res.RequireStatus(t, http.StatusOK)
	got := decodeJSON[shareLinkPreview](t, res)
	if got.ListID != groceriesID || got.ListName != "Groceries" || got.Owner.DisplayName != "Ana Souza" || got.AlreadyMember ||
		got.State != "works" {
		t.Fatalf("preview = %+v, want Groceries by Ana Souza, working, not yet a Member", got)
	}
	if lists := myLists(t, bruno); len(lists) != 0 {
		t.Fatalf("Bruno's Lists = %+v, want none: looking up doesn't join", lists)
	}
}

func TestAMemberOpeningAShareLinkJustGetsTheList(t *testing.T) {
	srv := testkit.NewServer(t)
	ana, bruno := srv.As(testkit.Ana), srv.As(testkit.Bruno)
	createList(t, ana, groceriesID, "Groceries")
	token := makeShareLink(t, ana, groceriesID)
	join(t, bruno, token).RequireStatus(t, http.StatusOK)

	for _, c := range []*testkit.Client{ana, bruno} {
		if got := decodeJSON[shareLinkPreview](t, lookup(t, c, token)); !got.AlreadyMember {
			t.Fatalf("preview = %+v, want alreadyMember", got)
		}
		res := join(t, c, token)
		res.RequireStatus(t, http.StatusOK)
		if l := decodeList(t, res); l.ID != groceriesID || l.MemberCount != 2 {
			t.Fatalf("joined %+v, want Groceries with its 2 Members", l)
		}
	}
	// Even once the link stopped working, a Member still lands on the List.
	srv.Clock.Advance(8 * 24 * time.Hour)
	join(t, bruno, token).RequireStatus(t, http.StatusOK)
}

func TestAnOldShareLinkIsRejectedSayingWhy(t *testing.T) {
	cases := []struct {
		name  string
		stop  func(srv *testkit.Server, ana *testkit.Client)
		code  string
		state string
	}{
		{"turned off", func(_ *testkit.Server, ana *testkit.Client) {
			ana.Delete(t, "/api/lists/"+groceriesID+"/share-link").RequireStatus(t, http.StatusOK)
		}, "share_link_revoked", "revoked"},
		{"replaced", func(_ *testkit.Server, ana *testkit.Client) {
			makeShareLink(t, ana, groceriesID)
		}, "share_link_replaced", "replaced"},
		{"expired", func(srv *testkit.Server, _ *testkit.Client) {
			srv.Clock.Advance(7 * 24 * time.Hour)
		}, "share_link_expired", "expired"},
	}
	for _, tc := range cases {
		t.Run(tc.name, func(t *testing.T) {
			srv := testkit.NewServer(t)
			ana, bruno := srv.As(testkit.Ana), srv.As(testkit.Bruno)
			createList(t, ana, groceriesID, "Groceries")
			token := makeShareLink(t, ana, groceriesID)

			tc.stop(srv, ana)

			res := join(t, bruno, token)
			res.RequireStatus(t, http.StatusConflict)
			res.RequireErrorCode(t, tc.code)
			// The landing still says whose link it was, and to which List.
			looked := lookup(t, bruno, token)
			looked.RequireStatus(t, http.StatusOK)
			if got := decodeJSON[shareLinkPreview](t, looked); got.State != tc.state || got.ListName != "Groceries" ||
				got.Owner.DisplayName != "Ana Souza" {
				t.Fatalf("preview = %+v, want Groceries by Ana Souza, %s", got, tc.state)
			}
			if lists := myLists(t, bruno); len(lists) != 0 {
				t.Fatalf("Bruno's Lists = %+v, want none", lists)
			}
		})
	}
}

func TestAShareLinkWorksUntilTheLastMomentOfItsSevenDays(t *testing.T) {
	srv := testkit.NewServer(t)
	ana := srv.As(testkit.Ana)
	createList(t, ana, groceriesID, "Groceries")
	token := makeShareLink(t, ana, groceriesID)

	srv.Clock.Advance(7*24*time.Hour - time.Second)

	join(t, srv.As(testkit.Bruno), token).RequireStatus(t, http.StatusOK)
}

func TestTheOwnerSeesWhetherAShareLinkIsActive(t *testing.T) {
	srv := testkit.NewServer(t)
	ana := srv.As(testkit.Ana)
	createList(t, ana, groceriesID, "Groceries")
	state := func() shareLinkState {
		res := ana.Get(t, "/api/lists/"+groceriesID+"/share-link")
		res.RequireStatus(t, http.StatusOK)
		return decodeJSON[shareLinkState](t, res)
	}

	if got := state(); got.Active || got.ExpiresAt != nil {
		t.Fatalf("before any link: %+v, want inactive", got)
	}
	makeShareLink(t, ana, groceriesID)
	if got := state(); !got.Active || got.ExpiresAt == nil || !got.ExpiresAt.Equal(srv.Clock.Now().Add(7*24*time.Hour)) {
		t.Fatalf("after making one: %+v, want active for 7 days", got)
	}
	res := ana.Delete(t, "/api/lists/"+groceriesID+"/share-link")
	res.RequireStatus(t, http.StatusOK)
	if got := decodeJSON[shareLinkState](t, res); got.Active {
		t.Fatalf("turning off returned %+v, want inactive", got)
	}
	if got := state(); got.Active {
		t.Fatalf("after turning off: %+v, want inactive", got)
	}
	ana.Delete(t, "/api/lists/"+groceriesID+"/share-link").RequireStatus(t, http.StatusOK)
	makeShareLink(t, ana, groceriesID)
	srv.Clock.Advance(7 * 24 * time.Hour)
	if got := state(); got.Active {
		t.Fatalf("after 7 days: %+v, want inactive", got)
	}
}

func TestOnlyTheOwnerManagesTheShareLink(t *testing.T) {
	srv := testkit.NewServer(t)
	ana, bruno := srv.As(testkit.Ana), srv.As(testkit.Bruno)
	createList(t, ana, groceriesID, "Groceries")
	token := makeShareLink(t, ana, groceriesID)
	join(t, bruno, token).RequireStatus(t, http.StatusOK)

	for _, res := range []*testkit.Response{
		bruno.Post(t, "/api/lists/"+groceriesID+"/share-link", ""),
		bruno.Delete(t, "/api/lists/"+groceriesID+"/share-link"),
		bruno.Get(t, "/api/lists/"+groceriesID+"/share-link"),
	} {
		res.RequireStatus(t, http.StatusForbidden)
		res.RequireErrorCode(t, "not_list_owner")
	}
	join(t, srv.As(carlaIdentity), token).RequireStatus(t, http.StatusOK)

	res := srv.As(carlaIdentity).Post(t, "/api/lists/"+otherListID+"/share-link", "")
	res.RequireStatus(t, http.StatusNotFound)
	res.RequireErrorCode(t, "list_not_found")
}

const otherListID = "0190a3b4-7c5d-7e6f-8a9b-0c1d2e3f4a5c"

func TestAnUnknownShareLinkIsNotFound(t *testing.T) {
	srv := testkit.NewServer(t)
	bruno := srv.As(testkit.Bruno)

	for _, res := range []*testkit.Response{lookup(t, bruno, "no-such-token"), join(t, bruno, "no-such-token")} {
		res.RequireStatus(t, http.StatusNotFound)
		res.RequireErrorCode(t, "share_link_not_found")
	}
	res := bruno.Post(t, "/api/share-links/join", `{"token": ""}`)
	res.RequireStatus(t, http.StatusBadRequest)
}

func TestAShareLinkToADeletedListIsRejected(t *testing.T) {
	srv := testkit.NewServer(t)
	ana := srv.As(testkit.Ana)
	createList(t, ana, groceriesID, "Groceries")
	token := makeShareLink(t, ana, groceriesID)
	ana.Delete(t, "/api/lists/"+groceriesID).RequireStatus(t, http.StatusOK)

	for _, res := range []*testkit.Response{lookup(t, srv.As(testkit.Bruno), token), join(t, srv.As(testkit.Bruno), token)} {
		res.RequireStatus(t, http.StatusConflict)
		res.RequireErrorCode(t, "list_deleted")
	}
	res := ana.Post(t, "/api/lists/"+groceriesID+"/share-link", "")
	res.RequireStatus(t, http.StatusConflict)
	res.RequireErrorCode(t, "list_deleted")
}

func TestJoiningAListThatAlreadyHasTwentyMembersIsRejected(t *testing.T) {
	srv := testkit.NewServer(t, generousRateLimits())
	ana := srv.As(testkit.Ana)
	createList(t, ana, groceriesID, "Groceries")
	token := makeShareLink(t, ana, groceriesID)
	for i := range 19 {
		friend := auth.Identity{Subject: fmt.Sprintf("firebase-uid-friend%d", i), Email: fmt.Sprintf("friend%d@example.com", i)}
		join(t, srv.As(friend), token).RequireStatus(t, http.StatusOK)
	}

	res := join(t, srv.As(carlaIdentity), token)

	res.RequireStatus(t, http.StatusConflict)
	res.RequireJSON(t, `{"code": "list_full", "limit": 20, "message": "the List already has the limit of 20 Members"}`)
	if got := myLists(t, ana)[0].MemberCount; got != 20 {
		t.Fatalf("memberCount = %d, want 20", got)
	}
}

func TestTheMemberLimitIsConfigurable(t *testing.T) {
	srv := testkit.NewServer(t, testkit.WithMaxMembersPerList(2))
	ana := srv.As(testkit.Ana)
	createList(t, ana, groceriesID, "Groceries")
	token := makeShareLink(t, ana, groceriesID)
	join(t, srv.As(testkit.Bruno), token).RequireStatus(t, http.StatusOK)

	res := join(t, srv.As(carlaIdentity), token)

	res.RequireStatus(t, http.StatusConflict)
	res.RequireJSON(t, `{"code": "list_full", "limit": 2, "message": "the List already has the limit of 2 Members"}`)
	if got := myLists(t, ana)[0].MemberCount; got != 2 {
		t.Fatalf("memberCount = %d, want 2", got)
	}
}

func TestTwoJoinsRacingForTheLastPlaceLetExactlyOneIn(t *testing.T) {
	srv := testkit.NewServer(t, generousRateLimits())
	ana := srv.As(testkit.Ana)
	createList(t, ana, groceriesID, "Groceries")
	token := makeShareLink(t, ana, groceriesID)
	for i := range 18 {
		friend := auth.Identity{Subject: fmt.Sprintf("firebase-uid-friend%d", i), Email: fmt.Sprintf("friend%d@example.com", i)}
		join(t, srv.As(friend), token).RequireStatus(t, http.StatusOK)
	}
	racers := []*testkit.Client{srv.As(testkit.Bruno), srv.As(carlaIdentity)}
	myLists(t, racers[0]) // sign both in first, so the race is only the join
	myLists(t, racers[1])

	statuses := make([]int, len(racers))
	var wg sync.WaitGroup
	for i, c := range racers {
		wg.Go(func() { statuses[i] = join(t, c, token).Status })
	}
	wg.Wait()

	ok := 0
	for _, s := range statuses {
		if s == http.StatusOK {
			ok++
		}
	}
	if ok != 1 {
		t.Fatalf("statuses = %v, want exactly one 200 and one 409", statuses)
	}
	if got := myLists(t, ana)[0].MemberCount; got != 20 {
		t.Fatalf("memberCount = %d, want 20", got)
	}
}

func TestALinkThatExpiredBeforeItWasReplacedSaysExpired(t *testing.T) {
	srv := testkit.NewServer(t)
	ana := srv.As(testkit.Ana)
	createList(t, ana, groceriesID, "Groceries")
	token := makeShareLink(t, ana, groceriesID)
	srv.Clock.Advance(8 * 24 * time.Hour)

	makeShareLink(t, ana, groceriesID)

	res := join(t, srv.As(testkit.Bruno), token)
	res.RequireStatus(t, http.StatusConflict)
	res.RequireErrorCode(t, "share_link_expired")
	if got := decodeJSON[shareLinkPreview](t, lookup(t, srv.As(testkit.Bruno), token)); got.State != "expired" {
		t.Fatalf("preview = %+v, want expired", got)
	}
}

func TestATokenLongerThanAnyShareLinkIsRejected(t *testing.T) {
	srv := testkit.NewServer(t)

	res := join(t, srv.As(testkit.Bruno), strings.Repeat("a", 129))

	res.RequireStatus(t, http.StatusBadRequest)
	res.RequireErrorCode(t, "invalid_request")
}
