package sync

import (
	"bytes"
	"context"
	"encoding/base64"
	"errors"
	"fmt"
	"strconv"
	"strings"
	"time"

	"github.com/google/uuid"
	"github.com/jackc/pgx/v5"

	"github.com/tsantanadev/cesta/backend/internal/lists"
	"github.com/tsantanadev/cesta/backend/internal/membership"
)

// DefaultPullLimit and MaxPullLimit bound how many changes one pull returns.
const (
	DefaultPullLimit = 500
	MaxPullLimit     = 1000
)

// ErrInvalidCursor is returned for a cursor this backend didn't issue.
var ErrInvalidCursor = errors.New("sync: invalid cursor")

// ErrInvalidLimit is returned for a pull limit outside 1..MaxPullLimit.
var ErrInvalidLimit = errors.New("sync: invalid limit")

// UserRef is a User as other Members see them.
type UserRef struct {
	ID           uuid.UUID
	DisplayName  string
	FormerMember bool
}

// Item is one thing to buy on a List.
type Item struct {
	ID       uuid.UUID
	ListID   uuid.UUID
	Name     string
	Quantity *string
	Unit     *string
	Note     *string
	AddedBy  UserRef
	AddedAt  time.Time
	// CheckedAt and CheckedBy are set while the Item is checked (in the basket).
	CheckedAt *time.Time
	CheckedBy *UserRef
	UpdatedAt time.Time
}

// HistoryEntry is an Item that was bought on a List: checked, then cleared.
// ItemID is the cleared Item's.
type HistoryEntry struct {
	ItemID    uuid.UUID
	ListID    uuid.UUID
	Name      string
	Quantity  *string
	Unit      *string
	Note      *string
	ClearedAt time.Time
	ClearedBy UserRef
}

// TombstoneType says what a Tombstone removes.
type TombstoneType string

// The kinds of tombstone.
const (
	// TombstoneItem is an Item that was removed.
	TombstoneItem TombstoneType = "item"
	// TombstoneList is a List the User can no longer see (it was deleted); the
	// device drops it and all its Items.
	TombstoneList TombstoneType = "list"
)

// TombstoneReason explains why a List tombstone was emitted.
type TombstoneReason string

// The reasons a List tombstone is emitted.
const (
	TombstoneReasonDeleted        TombstoneReason = "deleted"
	TombstoneReasonDeletedByOwner TombstoneReason = "deleted_by_owner"
	TombstoneReasonRemoved        TombstoneReason = "removed"
	TombstoneReasonLeft           TombstoneReason = "left"
)

// Tombstone tells a device to drop something it may hold.
type Tombstone struct {
	Type TombstoneType
	ID   uuid.UUID
	// ListID is set for TombstoneItem.
	ListID uuid.UUID
	// Reason is set for TombstoneList.
	Reason TombstoneReason
}

// Changes are what changed since a cursor.
type Changes struct {
	Items      []Item
	History    []HistoryEntry
	Tombstones []Tombstone
	// Cursor is where the next pull continues.
	Cursor string
	// HasMore is true when there are changes past Cursor already.
	HasMore bool
}

// position is a place in the ordered stream of changes: the change number,
// then the id to break ties (a List that becomes visible brings all its Items
// at one number).
type position struct {
	seq int64
	id  uuid.UUID
}

// cursor is where a pull continues: a position, and whether it is still part
// of an initial pull. An initial pull (from no cursor) leaves out the
// memberships the User ended before it, on every one of its pages, since the
// device never held those Lists.
type cursor struct {
	pos     position
	initial bool
}

// The cursor formats: "v1" continues an ordinary pull, "v1i" an initial pull
// with more pages to come.
const (
	cursorVersion        = "v1"
	initialCursorVersion = "v1i"
)

// String formats c as the opaque cursor a device sends back.
func (c cursor) String() string {
	version := cursorVersion
	if c.initial {
		version = initialCursorVersion
	}
	raw := version + ":" + strconv.FormatInt(c.pos.seq, 10) + ":" + c.pos.id.String()
	return base64.RawURLEncoding.EncodeToString([]byte(raw))
}

// parseCursor reads a cursor this backend issued; the empty cursor starts an
// initial pull from the beginning.
func parseCursor(s string) (cursor, error) {
	if s == "" {
		return cursor{initial: true}, nil
	}
	raw, err := base64.RawURLEncoding.DecodeString(s)
	if err != nil {
		return cursor{}, ErrInvalidCursor
	}
	parts := strings.Split(string(raw), ":")
	if len(parts) != 3 || (parts[0] != cursorVersion && parts[0] != initialCursorVersion) {
		return cursor{}, ErrInvalidCursor
	}
	seq, err := strconv.ParseInt(parts[1], 10, 64)
	if err != nil || seq < 0 {
		return cursor{}, ErrInvalidCursor
	}
	id, err := uuid.Parse(parts[2])
	if err != nil {
		return cursor{}, ErrInvalidCursor
	}
	return cursor{pos: position{seq: seq, id: id}, initial: parts[0] == initialCursorVersion}, nil
}

// Pull returns the changes past cursorText that userID should see, at most limit
// of them (0 means DefaultPullLimit). An empty cursor starts from the beginning.
func (s *Service) Pull(ctx context.Context, userID uuid.UUID, cursorText string, limit int) (Changes, error) {
	if limit == 0 {
		limit = DefaultPullLimit
	}
	if limit < 1 || limit > MaxPullLimit {
		return Changes{}, ErrInvalidLimit
	}
	from, err := parseCursor(cursorText)
	if err != nil {
		return Changes{}, err
	}
	var out Changes
	// One snapshot for the Lists the User sees and their changes.
	err = pgx.BeginTxFunc(ctx, s.db, pgx.TxOptions{IsoLevel: pgx.RepeatableRead, AccessMode: pgx.ReadOnly},
		func(tx pgx.Tx) error {
			var err error
			out, err = s.pull(ctx, tx, userID, from, limit)
			return err
		})
	if err != nil {
		return Changes{}, fmt.Errorf("sync: pull: %w", err)
	}
	s.metrics.recordPull(ctx, out)
	return out, nil
}

// listLoss is a List the User stopped seeing outside the live lists query
// (an ended membership or a List hard-deleted by its Owner's account deletion).
type listLoss struct {
	pos    position
	listID uuid.UUID
	reason TombstoneReason
}

// streamEntry is one item in the merged pull stream: either a List/Item change
// or a historical List-loss tombstone.
type streamEntry struct {
	pos    position
	change *lists.Change
	loss   *listLoss
}

func (p position) after(other position) bool {
	if p.seq != other.seq {
		return p.seq > other.seq
	}
	return bytes.Compare(p.id[:], other.id[:]) > 0
}

// mergeLosses merges already-sorted ended memberships and Owner-deleted List
// tombstones in (seq, id) order.
func mergeLosses(ended []membership.Ended, deletedLists []lists.DeletedListTombstone) ([]listLoss, error) {
	out := make([]listLoss, 0, len(ended)+len(deletedLists))
	i, j := 0, 0
	for i < len(ended) && j < len(deletedLists) {
		ep := position{seq: ended[i].Seq, id: ended[i].ListID}
		dp := position{seq: deletedLists[j].Seq, id: deletedLists[j].ListID}
		if dp.after(ep) {
			reason, err := tombstoneReason(ended[i].Reason)
			if err != nil {
				return nil, err
			}
			out = append(out, listLoss{pos: ep, listID: ended[i].ListID, reason: reason})
			i++
		} else {
			out = append(out, listLoss{pos: dp, listID: deletedLists[j].ListID, reason: TombstoneReasonDeletedByOwner})
			j++
		}
	}
	for ; i < len(ended); i++ {
		reason, err := tombstoneReason(ended[i].Reason)
		if err != nil {
			return nil, err
		}
		out = append(out, listLoss{
			pos:    position{seq: ended[i].Seq, id: ended[i].ListID},
			listID: ended[i].ListID,
			reason: reason,
		})
	}
	for ; j < len(deletedLists); j++ {
		out = append(out, listLoss{
			pos:    position{seq: deletedLists[j].Seq, id: deletedLists[j].ListID},
			listID: deletedLists[j].ListID,
			reason: TombstoneReasonDeletedByOwner,
		})
	}
	return out, nil
}

// mergeStream merges already-sorted changes and List losses in (seq, id) order.
func mergeStream(changes []lists.Change, losses []listLoss, from position, includeLosses bool) []streamEntry {
	var filtered []listLoss
	if includeLosses {
		for _, l := range losses {
			if l.pos.after(from) {
				filtered = append(filtered, l)
			}
		}
	}
	out := make([]streamEntry, 0, len(changes)+len(filtered))
	i, j := 0, 0
	for i < len(changes) && j < len(filtered) {
		cp := position{seq: changes[i].Seq, id: changes[i].ID}
		lp := filtered[j].pos
		if lp.after(cp) {
			c := changes[i]
			out = append(out, streamEntry{pos: cp, change: &c})
			i++
		} else {
			l := filtered[j]
			out = append(out, streamEntry{pos: lp, loss: &l})
			j++
		}
	}
	for ; i < len(changes); i++ {
		c := changes[i]
		out = append(out, streamEntry{pos: position{seq: c.Seq, id: c.ID}, change: &c})
	}
	for ; j < len(filtered); j++ {
		l := filtered[j]
		out = append(out, streamEntry{pos: l.pos, loss: &l})
	}
	return out
}

// pull reads, inside tx, the changes past from that userID should see: the
// Lists they joined (package membership), those Lists' changes (package
// lists), ended memberships and Owner-deleted List tombstones (except on an
// initial pull), and the names of the Users the Items mention (package identity).
func (s *Service) pull(
	ctx context.Context, tx pgx.Tx, userID uuid.UUID, from cursor, limit int,
) (Changes, error) {
	joined, err := s.members.JoinedIn(ctx, tx, userID)
	if err != nil {
		return Changes{}, err
	}
	ended, err := s.members.EndedIn(ctx, tx, userID)
	if err != nil {
		return Changes{}, err
	}
	deletedLists, err := s.lists.DeletedListTombstonesIn(ctx, tx, userID)
	if err != nil {
		return Changes{}, err
	}
	losses, err := mergeLosses(ended, deletedLists)
	if err != nil {
		return Changes{}, err
	}
	changes, err := s.lists.ChangesIn(ctx, tx, joined, from.pos.seq, from.pos.id, limit+1)
	if err != nil {
		return Changes{}, err
	}
	entries := mergeStream(changes, losses, from.pos, !from.initial)
	out := Changes{Items: []Item{}, History: []HistoryEntry{}, Tombstones: []Tombstone{}}
	if len(entries) > limit {
		entries, out.HasMore = entries[:limit], true
	}
	pageChanges := make([]lists.Change, 0, len(entries))
	for _, e := range entries {
		if e.change != nil {
			pageChanges = append(pageChanges, *e.change)
		}
	}
	names, err := s.identity.DisplayNamesIn(ctx, tx, mentioned(pageChanges))
	if err != nil {
		return Changes{}, err
	}
	membersByList, err := s.members.MembersOfIn(ctx, tx, listsIn(pageChanges))
	if err != nil {
		return Changes{}, err
	}
	activeByList := make(map[uuid.UUID]map[uuid.UUID]bool, len(membersByList))
	for listID, ms := range membersByList {
		set := make(map[uuid.UUID]bool, len(ms))
		for _, m := range ms {
			set[m.UserID] = true
		}
		activeByList[listID] = set
	}
	ref := func(listID, id uuid.UUID) UserRef {
		if !activeByList[listID][id] {
			return UserRef{ID: id, DisplayName: "", FormerMember: true}
		}
		return UserRef{ID: id, DisplayName: names[id]}
	}
	last := from.pos
	for _, entry := range entries {
		last = entry.pos
		if entry.loss != nil {
			out.Tombstones = append(out.Tombstones, Tombstone{
				Type:   TombstoneList,
				ID:     entry.loss.listID,
				Reason: entry.loss.reason,
			})
			continue
		}
		c := *entry.change
		switch c.Kind {
		case lists.ListDeleted:
			reason := TombstoneReasonDeletedByOwner
			if c.OwnerID == userID {
				reason = TombstoneReasonDeleted
			}
			out.Tombstones = append(out.Tombstones, Tombstone{
				Type:   TombstoneList,
				ID:     c.ID,
				Reason: reason,
			})
		case lists.ItemRemoved:
			out.Tombstones = append(out.Tombstones, Tombstone{Type: TombstoneItem, ID: c.ID, ListID: c.ListID})
		case lists.HistoryRecorded:
			h := c.History
			out.History = append(out.History, HistoryEntry{
				ItemID: h.ItemID, ListID: h.ListID, Name: h.Name,
				Quantity: h.Quantity, Unit: h.Unit, Note: h.Note,
				ClearedAt: h.ClearedAt, ClearedBy: ref(h.ListID, h.ClearedBy),
			})
		case lists.ItemChanged:
			it := c.Item
			item := Item{
				ID: it.ID, ListID: it.ListID, Name: it.Name,
				Quantity: it.Quantity, Unit: it.Unit, Note: it.Note,
				AddedBy: ref(it.ListID, it.AddedBy), AddedAt: it.AddedAt,
				CheckedAt: it.CheckedAt, UpdatedAt: it.UpdatedAt,
			}
			if it.CheckedBy != nil {
				by := ref(it.ListID, *it.CheckedBy)
				item.CheckedBy = &by
			}
			out.Items = append(out.Items, item)
		}
	}
	if from.initial && !out.HasMore {
		for _, l := range losses {
			if l.pos.after(last) {
				last = l.pos
			}
		}
	}
	out.Cursor = cursor{pos: last, initial: from.initial && out.HasMore}.String()
	return out, nil
}

// tombstoneReason is why a device loses a List whose membership ended for reason.
func tombstoneReason(reason membership.RemovalReason) (TombstoneReason, error) {
	switch reason {
	case membership.RemovalRemoved:
		return TombstoneReasonRemoved, nil
	case membership.RemovalLeft:
		return TombstoneReasonLeft, nil
	}
	return "", fmt.Errorf("unknown membership removal reason %q", reason)
}

// mentioned returns the Users who added or checked the Items in changes, or
// cleared their history entries.
func mentioned(changes []lists.Change) []uuid.UUID {
	seen := map[uuid.UUID]bool{}
	var ids []uuid.UUID
	add := func(id uuid.UUID) {
		if !seen[id] {
			seen[id] = true
			ids = append(ids, id)
		}
	}
	for _, c := range changes {
		if c.History != nil {
			add(c.History.ClearedBy)
		}
		if c.Item == nil {
			continue
		}
		add(c.Item.AddedBy)
		if c.Item.CheckedBy != nil {
			add(*c.Item.CheckedBy)
		}
	}
	return ids
}

// listsIn returns the distinct List IDs of Items and History entries in changes.
func listsIn(changes []lists.Change) []uuid.UUID {
	seen := map[uuid.UUID]bool{}
	var ids []uuid.UUID
	for _, c := range changes {
		if c.Item == nil && c.History == nil {
			continue
		}
		if !seen[c.ListID] {
			seen[c.ListID] = true
			ids = append(ids, c.ListID)
		}
	}
	return ids
}
