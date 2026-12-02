// Package lists owns Lists and their Items: creating, naming, deleting and
// restoring Lists, purging deleted ones after RestoreWindow, and adding,
// changing, checking and removing Items. Package sync carries Item changes to
// and from devices (ADR-0001) and calls this package to apply and read them.
//
// Every change a sync pull must see is numbered by package changeseq: an
// Item's every change, a List's deletion and restore, so pulls tell
// Members the List went away or came back, and a User's membership of a List
// ending or starting again, so pulls show them as a former Member, or by name
// again, on the Items and history entries they are named on.
//
// Who may see or change a List is decided by package membership; this package
// asks it and never reads list_members itself. Users are known only by ID.
package lists

import (
	"context"
	"errors"
	"fmt"
	"time"

	"github.com/google/uuid"
	"github.com/jackc/pgx/v5"
	"github.com/jackc/pgx/v5/pgxpool"

	"github.com/tsantanadev/cesta/backend/internal/membership"
	"github.com/tsantanadev/cesta/backend/internal/platform/changeseq"
	"github.com/tsantanadev/cesta/backend/internal/platform/clock"
	"github.com/tsantanadev/cesta/backend/internal/platform/names"
)

// MaxNameLength is the longest List name, in characters.
const MaxNameLength = 60

// DefaultMaxPerUser is how many Lists a User can own that are not deleted.
const DefaultMaxPerUser = 100

var (
	// ErrInvalidName is returned for a name that is empty after trimming, longer
	// than MaxNameLength or contains control characters.
	ErrInvalidName error = listError("invalid list name")
	// ErrIDTaken is returned when creating a List with an ID another User's List has.
	ErrIDTaken error = listError("list id taken")
	// ErrLimitReached is returned when the User already owns the most Lists allowed.
	ErrLimitReached error = listError("list limit reached")
	// ErrNotFound is returned when the List doesn't exist, is gone for good, or
	// the User is not a Member of it. The three are indistinguishable on purpose.
	ErrNotFound error = listError("list not found")
	// ErrNotOwner is returned when a Member who is not the Owner tries an Owner-only change.
	ErrNotOwner error = listError("not the list owner")
	// ErrNotAMember is returned for an Item change pushed by a former Member
	// who was removed or left the List.
	ErrNotAMember error = listError("not a member of the list")
	// ErrDeleted is returned for a change to a deleted List other than restoring it.
	ErrDeleted error = listError("list deleted")
)

// RestoreWindow is how long after deletion the Owner can restore a List. After
// it the List is gone, and the purge removes it.
const RestoreWindow = 30 * 24 * time.Hour

// Summary is a List as one of its Members sees it.
type Summary struct {
	ID        uuid.UUID
	Name      string
	Role      membership.Role
	Members   []membership.Member
	CreatedAt time.Time
}

// Deleted is a deleted List its Owner can still restore.
type Deleted struct {
	ID        uuid.UUID
	Name      string
	DeletedAt time.Time
	// PurgeAt is when the List stops being restorable: DeletedAt + RestoreWindow.
	PurgeAt time.Time
}

// Service manages Lists.
type Service struct {
	db         *pgxpool.Pool
	clock      clock.Clock
	members    *membership.Service
	maxPerUser int
	maxItems   int
}

// Limits are how much a User and a List can hold. Zero fields take the defaults.
type Limits struct {
	// ListsPerUser is how many live Lists a User can own; 0 means DefaultMaxPerUser.
	ListsPerUser int
	// ItemsPerList is how many Items a List can hold; 0 means DefaultMaxItemsPerList.
	ItemsPerList int
}

// NewService returns a Service backed by db, with limits.
func NewService(db *pgxpool.Pool, c clock.Clock, members *membership.Service, limits Limits) *Service {
	if limits.ListsPerUser <= 0 {
		limits.ListsPerUser = DefaultMaxPerUser
	}
	if limits.ItemsPerList <= 0 {
		limits.ItemsPerList = DefaultMaxItemsPerList
	}
	return &Service{db: db, clock: c, members: members, maxPerUser: limits.ListsPerUser, maxItems: limits.ItemsPerList}
}

// MaxPerUser returns the configured maximum number of live Lists a User can own.
func (s *Service) MaxPerUser() int {
	return s.maxPerUser
}

// MaxMembersPerList returns the configured maximum number of Members a List
// can have, including the Owner.
func (s *Service) MaxMembersPerList() int {
	return s.members.MaxPerList()
}

// Create makes a List with the client-chosen id, owned by owner. Retrying with
// an id owner already has returns that List unchanged and created false.
func (s *Service) Create(ctx context.Context, owner, id uuid.UUID, name string) (sum Summary, created bool, err error) {
	name, ok := normalizeName(name)
	if !ok {
		return Summary{}, false, ErrInvalidName
	}
	now := s.clock.Now()
	err = pgx.BeginFunc(ctx, s.db, func(tx pgx.Tx) error {
		// Lock the owner first so a retry racing the original create sees it.
		if err := lockOwner(ctx, tx, owner); err != nil {
			return err
		}
		var existingOwner uuid.UUID
		var deletedAt *time.Time
		err := tx.QueryRow(ctx, "SELECT owner_id, deleted_at FROM lists WHERE id = $1", id).
			Scan(&existingOwner, &deletedAt)
		switch {
		case err == nil && existingOwner == owner && deletedAt != nil:
			return ErrDeleted
		case err == nil && existingOwner == owner:
			return nil // a retry
		case err == nil:
			return ErrIDTaken
		case !errors.Is(err, pgx.ErrNoRows):
			return err
		}
		if err := s.requireRoomFor(ctx, tx, owner); err != nil {
			return err
		}
		tag, err := tx.Exec(ctx, `
			INSERT INTO lists (id, owner_id, name, created_at, updated_at) VALUES ($1, $2, $3, $4, $4)
			ON CONFLICT (id) DO NOTHING`, id, owner, name, now)
		if err != nil {
			return err
		}
		if tag.RowsAffected() == 0 {
			return ErrIDTaken // another User created it concurrently
		}
		created = true
		return s.members.Grant(ctx, tx, id, owner, membership.Owner, now)
	})
	if err != nil {
		return Summary{}, false, wrap("create", err)
	}
	sum, err = s.Get(ctx, owner, id)
	return sum, created, err
}

// Mine returns every List userID is a Member of that is not deleted, newest first.
func (s *Service) Mine(ctx context.Context, userID uuid.UUID) ([]Summary, error) {
	ms, err := s.members.Memberships(ctx, userID)
	if err != nil {
		return nil, err
	}
	byList := make(map[uuid.UUID]membership.Membership, len(ms))
	ids := make([]uuid.UUID, 0, len(ms))
	for _, m := range ms {
		byList[m.ListID] = m
		ids = append(ids, m.ListID)
	}
	rows, err := s.db.Query(ctx, `
		SELECT id, name, created_at FROM lists
		WHERE id = ANY($1) AND deleted_at IS NULL
		ORDER BY created_at DESC, id`, ids)
	if err != nil {
		return nil, wrap("mine", err)
	}
	out, err := pgx.CollectRows(rows, func(row pgx.CollectableRow) (Summary, error) {
		var l Summary
		if err := row.Scan(&l.ID, &l.Name, &l.CreatedAt); err != nil {
			return Summary{}, err
		}
		l.Role = byList[l.ID].Role
		return l, nil
	})
	if err != nil {
		return nil, wrap("mine", err)
	}
	liveIDs := make([]uuid.UUID, 0, len(out))
	for _, l := range out {
		liveIDs = append(liveIDs, l.ID)
	}
	membersByList, err := s.members.MembersOf(ctx, liveIDs)
	if err != nil {
		return nil, err
	}
	// The Members are read after the memberships, so userID may have been
	// removed from, or left, a List in between: it is no longer theirs.
	kept := out[:0]
	for _, l := range out {
		ms := membersByList[l.ID]
		if _, ok := roleOfMember(ms, userID); !ok {
			continue
		}
		l.Members = ms
		kept = append(kept, l)
	}
	return kept, nil
}

// Rename sets the name of a List userID owns.
func (s *Service) Rename(ctx context.Context, userID, listID uuid.UUID, name string) (Summary, error) {
	name, ok := normalizeName(name)
	if !ok {
		return Summary{}, ErrInvalidName
	}
	err := pgx.BeginFunc(ctx, s.db, func(tx pgx.Tx) error {
		l, err := s.lockOwned(ctx, tx, userID, listID)
		if err != nil {
			return err
		}
		if l.deletedAt != nil {
			return ErrDeleted
		}
		_, err = tx.Exec(ctx,
			"UPDATE lists SET name = $2, updated_at = $3 WHERE id = $1 AND deleted_at IS NULL",
			listID, name, s.clock.Now())
		return err
	})
	if err != nil {
		return Summary{}, wrap("rename", err)
	}
	return s.Get(ctx, userID, listID)
}

// Delete deletes a List userID owns, for every Member at once. The Owner can
// restore it within RestoreWindow. Deleting a deleted List changes nothing.
func (s *Service) Delete(ctx context.Context, userID, listID uuid.UUID) (Deleted, error) {
	d := Deleted{ID: listID}
	err := pgx.BeginFunc(ctx, s.db, func(tx pgx.Tx) error {
		l, err := s.lockOwned(ctx, tx, userID, listID)
		if err != nil {
			return err
		}
		d.Name = l.name
		if l.deletedAt != nil {
			d.DeletedAt = l.deletedAt.UTC() // keep the original deletion time
			return nil
		}
		d.DeletedAt = s.clock.Now()
		seq, err := changeseq.Next(ctx, tx)
		if err != nil {
			return err
		}
		_, err = tx.Exec(ctx, "UPDATE lists SET deleted_at = $2, updated_at = $2, visible_seq = $3 WHERE id = $1",
			listID, d.DeletedAt, seq)
		return err
	})
	if err != nil {
		return Deleted{}, wrap("delete", err)
	}
	d.PurgeAt = d.DeletedAt.Add(RestoreWindow)
	return d, nil
}

// Restore brings back a List userID owns and deleted less than RestoreWindow
// ago, for every Member. Restoring a List that isn't deleted changes nothing.
func (s *Service) Restore(ctx context.Context, userID, listID uuid.UUID) (Summary, error) {
	err := pgx.BeginFunc(ctx, s.db, func(tx pgx.Tx) error {
		// The owner before the List, in the same order as Create.
		if err := lockOwner(ctx, tx, userID); err != nil {
			return err
		}
		l, err := s.lockOwned(ctx, tx, userID, listID)
		if err != nil || l.deletedAt == nil {
			return err
		}
		if err := s.requireRoomFor(ctx, tx, userID); err != nil {
			return err
		}
		seq, err := changeseq.Next(ctx, tx)
		if err != nil {
			return err
		}
		_, err = tx.Exec(ctx, "UPDATE lists SET deleted_at = NULL, updated_at = $2, visible_seq = $3 WHERE id = $1",
			listID, s.clock.Now(), seq)
		return err
	})
	if err != nil {
		return Summary{}, wrap("restore", err)
	}
	return s.Get(ctx, userID, listID)
}

// lockOwner takes a transaction-scoped advisory lock for owner. Every change
// that adds to the Lists owner owns takes it first, so two at the limit can't
// both pass.
func lockOwner(ctx context.Context, tx pgx.Tx, owner uuid.UUID) error {
	_, err := tx.Exec(ctx, "SELECT pg_advisory_xact_lock(hashtextextended('lists:owner:' || $1, 0))", owner.String())
	return err
}

// requireRoomFor returns ErrLimitReached if owner already owns the most Lists
// allowed. The caller holds lockOwner.
func (s *Service) requireRoomFor(ctx context.Context, tx pgx.Tx, owner uuid.UUID) error {
	var owned int
	if err := tx.QueryRow(ctx,
		"SELECT count(*) FROM lists WHERE owner_id = $1 AND deleted_at IS NULL", owner).Scan(&owned); err != nil {
		return err
	}
	if owned >= s.maxPerUser {
		return ErrLimitReached
	}
	return nil
}

// Purge removes for good every List deleted at least RestoreWindow before now,
// with its memberships, as well as deleted_list_tombstones older than
// RestoreWindow, and returns how many Lists it removed. Reads already treat
// such Lists as gone, so how long after the window the purge runs doesn't show.
func (s *Service) Purge(ctx context.Context, now time.Time) (int, error) {
	var n int
	cutoff := now.Add(-RestoreWindow)
	err := pgx.BeginFunc(ctx, s.db, func(tx pgx.Tx) error {
		tag, err := tx.Exec(ctx,
			"DELETE FROM lists WHERE deleted_at IS NOT NULL AND deleted_at <= $1", cutoff)
		if err != nil {
			return wrap("purge", err)
		}
		if _, err := tx.Exec(ctx,
			"DELETE FROM deleted_list_tombstones WHERE deleted_at <= $1", cutoff); err != nil {
			return wrap("purge", err)
		}
		n = int(tag.RowsAffected())
		return nil
	})
	return n, err
}

// RecentlyDeleted returns the Lists owner deleted and can still restore, most
// recently deleted first. Lists other Users own never appear here.
func (s *Service) RecentlyDeleted(ctx context.Context, owner uuid.UUID) ([]Deleted, error) {
	rows, err := s.db.Query(ctx, `
		SELECT id, name, deleted_at FROM lists
		WHERE owner_id = $1 AND deleted_at IS NOT NULL AND deleted_at > $2
		ORDER BY deleted_at DESC, id`, owner, s.clock.Now().Add(-RestoreWindow))
	if err != nil {
		return nil, wrap("recently deleted", err)
	}
	out, err := pgx.CollectRows(rows, func(row pgx.CollectableRow) (Deleted, error) {
		var d Deleted
		err := row.Scan(&d.ID, &d.Name, &d.DeletedAt)
		d.DeletedAt = d.DeletedAt.UTC()
		d.PurgeAt = d.DeletedAt.Add(RestoreWindow)
		return d, err
	})
	if err != nil {
		return nil, wrap("recently deleted", err)
	}
	return out, nil
}

// listRow is the state of a List the access checks need.
type listRow struct {
	name      string
	deletedAt *time.Time
}

// The two ways the access checks read a List's row: as a plain read, or
// locked until the transaction ends, so the caller's change can't race a
// delete or the purge.
const (
	readList = "SELECT name, deleted_at FROM lists WHERE id = $1"
	lockList = readList + " FOR UPDATE"
)

// lockOwned locks listID until tx ends and returns it if userID owns it. It
// returns ErrNotFound if userID is not a Member or the List is gone (purged, or
// deleted longer than RestoreWindow ago), and ErrNotOwner for any other Member.
func (s *Service) lockOwned(ctx context.Context, tx pgx.Tx, userID, listID uuid.UUID) (listRow, error) {
	return s.owned(ctx, tx, lockList, userID, listID)
}

// owned is lockOwned, reading the List's row with query (readList or lockList).
// Locking the List before reading list_members keeps lock order uniform everywhere.
func (s *Service) owned(ctx context.Context, tx pgx.Tx, query string, userID, listID uuid.UUID) (listRow, error) {
	l, role, err := s.withRole(ctx, tx, query, userID, listID)
	if err != nil {
		return listRow{}, err
	}
	if role != membership.Owner {
		return listRow{}, ErrNotOwner
	}
	return l, nil
}

// member reads listID with query (readList or lockList) and verifies userID is
// an active Member of it.
func (s *Service) member(ctx context.Context, tx pgx.Tx, query string, userID, listID uuid.UUID) (listRow, error) {
	l, _, err := s.withRole(ctx, tx, query, userID, listID)
	return l, err
}

// withRole reads listID with query (readList or lockList) and userID's active
// Role on it, or ErrNotFound if they have none.
func (s *Service) withRole(
	ctx context.Context, tx pgx.Tx, query string, userID, listID uuid.UUID,
) (listRow, membership.Role, error) {
	l, err := s.existing(ctx, tx, query, listID)
	if err != nil {
		return listRow{}, "", err
	}
	role, err := s.members.RoleIn(ctx, tx, listID, userID)
	if errors.Is(err, membership.ErrNotAMember) {
		return listRow{}, "", ErrNotFound
	}
	if err != nil {
		return listRow{}, "", err
	}
	return l, role, nil
}

// existing reads listID with query (readList or lockList), whoever asks. It
// returns ErrNotFound if the List is gone: purged, or deleted longer than
// RestoreWindow ago.
func (s *Service) existing(ctx context.Context, tx pgx.Tx, query string, listID uuid.UUID) (listRow, error) {
	var l listRow
	err := tx.QueryRow(ctx, query, listID).Scan(&l.name, &l.deletedAt)
	switch {
	case errors.Is(err, pgx.ErrNoRows):
		return listRow{}, ErrNotFound
	case err != nil:
		return listRow{}, err
	case l.deletedAt != nil && !s.restorable(*l.deletedAt):
		return listRow{}, ErrNotFound
	}
	return l, nil
}

// restorable reports whether a List deleted at deletedAt can still be restored.
func (s *Service) restorable(deletedAt time.Time) bool {
	return s.clock.Now().Before(deletedAt.Add(RestoreWindow))
}

// Get returns listID as userID sees it, or ErrNotFound if userID is not a
// Member (or it was purged since the caller's change committed).
func (s *Service) Get(ctx context.Context, userID, listID uuid.UUID) (Summary, error) {
	byList, err := s.members.MembersOf(ctx, []uuid.UUID{listID})
	if err != nil {
		return Summary{}, err
	}
	ms := byList[listID]
	role, ok := roleOfMember(ms, userID)
	if !ok {
		return Summary{}, ErrNotFound
	}
	l := Summary{ID: listID, Role: role, Members: ms}
	err = s.db.QueryRow(ctx, "SELECT name, created_at FROM lists WHERE id = $1", listID).Scan(&l.Name, &l.CreatedAt)
	if errors.Is(err, pgx.ErrNoRows) {
		return Summary{}, ErrNotFound
	}
	if err != nil {
		return Summary{}, wrap("read", err)
	}
	return l, nil
}

func roleOfMember(ms []membership.Member, userID uuid.UUID) (membership.Role, bool) {
	for _, m := range ms {
		if m.UserID == userID {
			return m.Role, true
		}
	}
	return "", false
}

// Members returns the active Members of listID, which userID must be an active
// Member of and which must not be deleted. It returns ErrNotFound or ErrDeleted.
func (s *Service) Members(ctx context.Context, userID, listID uuid.UUID) ([]membership.Member, error) {
	var ms []membership.Member
	err := pgx.BeginTxFunc(ctx, s.db, pgx.TxOptions{IsoLevel: pgx.RepeatableRead, AccessMode: pgx.ReadOnly},
		func(tx pgx.Tx) error {
			if _, err := live(s.member(ctx, tx, readList, userID, listID)); err != nil {
				return err
			}
			byList, err := s.members.MembersOfIn(ctx, tx, []uuid.UUID{listID})
			if err != nil {
				return err
			}
			ms = byList[listID]
			return nil
		})
	if err != nil {
		return nil, wrap("members", err)
	}
	return ms, nil
}

// RemoveMember removes targetUserID from listID, which ownerID must own and
// which must not be deleted. It returns ErrNotFound, ErrNotOwner, ErrDeleted,
// membership.ErrCannotRemoveOwner or membership.ErrMemberNotFound.
func (s *Service) RemoveMember(ctx context.Context, ownerID, listID, targetUserID uuid.UUID) error {
	err := pgx.BeginFunc(ctx, s.db, func(tx pgx.Tx) error {
		if _, err := s.LockOwnedLive(ctx, tx, ownerID, listID); err != nil {
			return err
		}
		return s.ChangeMembershipIn(ctx, tx, listID, targetUserID, func() (bool, error) {
			return true, s.members.Remove(ctx, tx, listID, targetUserID, s.clock.Now())
		})
	})
	return wrap("remove member", err)
}

// ChangeMembershipIn runs change, which starts or ends userID's membership of
// listID inside the caller's transaction tx and says whether it did. If it
// did, every Item of the List that userID added or checked, and every history
// entry they cleared, gets a new change number, so devices that already hold
// them pull them again, with userID shown as a former Member or by name. The
// caller holds a lock on the List.
//
// Those rows are locked before change runs, since change takes the change
// number lock (package changeseq), which comes after every row lock.
func (s *Service) ChangeMembershipIn(
	ctx context.Context, tx pgx.Tx, listID, userID uuid.UUID, change func() (bool, error),
) error {
	if _, err := tx.Exec(ctx, `
		SELECT 1 FROM items
		WHERE list_id = $1 AND deleted_at IS NULL AND (added_by = $2 OR checked_by = $2)
		FOR UPDATE`, listID, userID); err != nil {
		return wrap("lock mentions", err)
	}
	if _, err := tx.Exec(ctx, "SELECT 1 FROM item_history WHERE list_id = $1 AND cleared_by = $2 FOR UPDATE",
		listID, userID); err != nil {
		return wrap("lock mentions", err)
	}
	changed, err := change()
	if err != nil || !changed {
		return err
	}
	seq, err := changeseq.Next(ctx, tx)
	if err != nil {
		return wrap("renumber mentions", err)
	}
	if _, err := tx.Exec(ctx, `
		UPDATE items SET seq = $3
		WHERE list_id = $1 AND deleted_at IS NULL AND (added_by = $2 OR checked_by = $2)`,
		listID, userID, seq); err != nil {
		return wrap("renumber mentions", err)
	}
	if _, err := tx.Exec(ctx, "UPDATE item_history SET seq = $3 WHERE list_id = $1 AND cleared_by = $2",
		listID, userID, seq); err != nil {
		return wrap("renumber mentions", err)
	}
	return nil
}

// Leave ends userID's Editor membership on listID, which must not be deleted.
// It returns ErrNotFound, ErrDeleted or membership.ErrOwnerCannotLeave.
func (s *Service) Leave(ctx context.Context, userID, listID uuid.UUID) error {
	err := pgx.BeginFunc(ctx, s.db, func(tx pgx.Tx) error {
		if _, err := live(s.member(ctx, tx, lockList, userID, listID)); err != nil {
			return err
		}
		return s.ChangeMembershipIn(ctx, tx, listID, userID, func() (bool, error) {
			return true, s.members.Leave(ctx, tx, listID, userID, s.clock.Now())
		})
	})
	return wrap("leave", err)
}

// PrepareUserDeletionIn runs inside the User-deletion transaction before
// deleting the users row. It locks all relevant Lists in deterministic id
// order, locks active Editors on owned Lists plus Items and Item history
// mentioning userID on other Owners' Lists, then takes changeseq.Next last
// (when needed) to:
//   - record deleted_list_tombstones for active Editors of live owned Lists
//     at the new change number, and preserve existing (visible_seq, deleted_at)
//     tombstones for already soft-deleted owned Lists so offline Editors still
//     receive deleted_by_owner without duplicating it for caught-up Editors, and
//   - renumber Items and Item history on other Owners' Lists so surviving
//     Members pull userID as a former Member on incremental syncs.
func (s *Service) PrepareUserDeletionIn(ctx context.Context, tx pgx.Tx, userID uuid.UUID, now time.Time) error {
	if err := lockOwner(ctx, tx, userID); err != nil {
		return wrap("prepare user deletion", err)
	}
	rows, err := tx.Query(ctx, `
		SELECT id, owner_id, deleted_at, visible_seq
		FROM lists
		WHERE id IN (
			SELECT id FROM lists WHERE owner_id = $1
			UNION
			SELECT list_id FROM list_members WHERE user_id = $1
			UNION
			SELECT list_id FROM items WHERE deleted_at IS NULL AND (added_by = $1 OR checked_by = $1)
			UNION
			SELECT list_id FROM item_history WHERE cleared_by = $1
		)
		ORDER BY id
		FOR UPDATE`, userID)
	if err != nil {
		return wrap("prepare user deletion", err)
	}
	type lockedList struct {
		id         uuid.UUID
		ownerID    uuid.UUID
		deletedAt  *time.Time
		visibleSeq int64
	}
	locked, err := pgx.CollectRows(rows, func(row pgx.CollectableRow) (lockedList, error) {
		var l lockedList
		err := row.Scan(&l.id, &l.ownerID, &l.deletedAt, &l.visibleSeq)
		return l, err
	})
	if err != nil {
		return wrap("prepare user deletion", err)
	}
	var ownedIDs, otherListIDs []uuid.UUID
	softDeleted := make(map[uuid.UUID]lockedList)
	for _, l := range locked {
		if l.ownerID == userID {
			ownedIDs = append(ownedIDs, l.id)
			if l.deletedAt != nil {
				softDeleted[l.id] = l
			}
		} else {
			otherListIDs = append(otherListIDs, l.id)
		}
	}
	editors, err := s.members.LockActiveEditorsIn(ctx, tx, ownedIDs, userID)
	if err != nil {
		return wrap("prepare user deletion", err)
	}
	hasLiveEditors := false
	for _, e := range editors {
		if _, isSoftDeleted := softDeleted[e.ListID]; !isSoftDeleted {
			hasLiveEditors = true
			break
		}
	}
	var hasItems, hasHistory bool
	if len(otherListIDs) > 0 {
		tag, err := tx.Exec(ctx, `
			SELECT 1 FROM items
			WHERE list_id = ANY($1) AND deleted_at IS NULL AND (added_by = $2 OR checked_by = $2)
			ORDER BY id
			FOR UPDATE`, otherListIDs, userID)
		if err != nil {
			return wrap("prepare user deletion", err)
		}
		hasItems = tag.RowsAffected() > 0

		tag, err = tx.Exec(ctx, `
			SELECT 1 FROM item_history
			WHERE list_id = ANY($1) AND cleared_by = $2
			ORDER BY item_id
			FOR UPDATE`, otherListIDs, userID)
		if err != nil {
			return wrap("prepare user deletion", err)
		}
		hasHistory = tag.RowsAffected() > 0
	}
	if len(editors) == 0 && !hasItems && !hasHistory {
		return nil
	}
	var seq int64
	if hasLiveEditors || hasItems || hasHistory {
		seq, err = changeseq.Next(ctx, tx)
		if err != nil {
			return wrap("prepare user deletion", err)
		}
	}
	if len(editors) > 0 {
		tombstoneListIDs := make([]uuid.UUID, len(editors))
		tombstoneUserIDs := make([]uuid.UUID, len(editors))
		tombstoneSeqs := make([]int64, len(editors))
		tombstoneDeletedAt := make([]time.Time, len(editors))
		for i, e := range editors {
			tombstoneListIDs[i] = e.ListID
			tombstoneUserIDs[i] = e.UserID
			if sd, ok := softDeleted[e.ListID]; ok {
				tombstoneSeqs[i] = sd.visibleSeq
				tombstoneDeletedAt[i] = *sd.deletedAt
			} else {
				tombstoneSeqs[i] = seq
				tombstoneDeletedAt[i] = now
			}
		}
		if _, err := tx.Exec(ctx, `
			INSERT INTO deleted_list_tombstones (list_id, user_id, seq, deleted_at)
			SELECT e.list_id, e.user_id, e.seq, e.deleted_at
			FROM unnest($1::uuid[], $2::uuid[], $3::bigint[], $4::timestamptz[]) AS e(list_id, user_id, seq, deleted_at)
			ON CONFLICT (list_id, user_id) DO UPDATE
			SET seq = EXCLUDED.seq, deleted_at = EXCLUDED.deleted_at`,
			tombstoneListIDs, tombstoneUserIDs, tombstoneSeqs, tombstoneDeletedAt); err != nil {
			return wrap("prepare user deletion", err)
		}
	}
	if hasItems {
		if _, err := tx.Exec(ctx, `
			UPDATE items SET seq = $3
			WHERE list_id = ANY($1) AND deleted_at IS NULL AND (added_by = $2 OR checked_by = $2)`,
			otherListIDs, userID, seq); err != nil {
			return wrap("prepare user deletion", err)
		}
	}
	if hasHistory {
		if _, err := tx.Exec(ctx, `
			UPDATE item_history SET seq = $3
			WHERE list_id = ANY($1) AND cleared_by = $2`,
			otherListIDs, userID, seq); err != nil {
			return wrap("prepare user deletion", err)
		}
	}
	return nil
}

// listError is the type of this package's sentinel errors, so wrap can pass
// every one of them through without keeping a list.
type listError string

func (e listError) Error() string { return string(e) }

// wrap adds context to unexpected errors and passes sentinel errors through.
func wrap(what string, err error) error {
	if err == nil {
		return nil
	}
	if _, ok := errors.AsType[listError](err); ok {
		return err
	}
	return fmt.Errorf("lists: %s: %w", what, err)
}

// normalizeName trims name and reports whether it is acceptable.
func normalizeName(name string) (string, bool) {
	return names.Normalize(name, MaxNameLength)
}

// LockOwnedLive locks listID until tx ends and returns its name, if userID
// owns it and it is not deleted. It returns ErrNotFound, ErrNotOwner or
// ErrDeleted otherwise. Package sharing calls it before an Owner-only change.
func (s *Service) LockOwnedLive(ctx context.Context, tx pgx.Tx, userID, listID uuid.UUID) (string, error) {
	return live(s.owned(ctx, tx, lockList, userID, listID))
}

// OwnedLive is LockOwnedLive without the lock, for a read: package sharing
// calls it before showing the Owner the List's Share link.
func (s *Service) OwnedLive(ctx context.Context, tx pgx.Tx, userID, listID uuid.UUID) (string, error) {
	return live(s.owned(ctx, tx, readList, userID, listID))
}

// LockLive locks listID until tx ends and returns its name, whoever asks. It
// returns ErrNotFound if the List is gone and ErrDeleted if it is deleted.
// Package sharing calls it before someone joins the List.
func (s *Service) LockLive(ctx context.Context, tx pgx.Tx, listID uuid.UUID) (string, error) {
	return live(s.existing(ctx, tx, lockList, listID))
}

// Live is LockLive without the lock, for a read: package sharing calls it
// before showing a Share link's landing.
func (s *Service) Live(ctx context.Context, tx pgx.Tx, listID uuid.UUID) (string, error) {
	return live(s.existing(ctx, tx, readList, listID))
}

// live returns the name of the List read into l, or ErrDeleted if it is deleted.
func live(l listRow, err error) (string, error) {
	switch {
	case err != nil:
		return "", wrap("read", err)
	case l.deletedAt != nil:
		return "", ErrDeleted
	}
	return l.name, nil
}
