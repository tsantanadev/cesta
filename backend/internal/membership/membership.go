// Package membership owns who is a Member of which List and with what Role.
// It is the authorization source for List access: other modules ask it whether
// a User is a Member, and whether they are the Owner.
//
// It knows Lists and Users only by ID. The lists module calls Grant inside its
// own transaction when it creates a List, so the List and its Owner appear together.
package membership

import (
	"context"
	"errors"
	"fmt"
	"time"

	"github.com/google/uuid"
	"github.com/jackc/pgx/v5"
	"github.com/jackc/pgx/v5/pgxpool"

	"github.com/tsantanadev/cesta/backend/internal/platform/changeseq"
)

// Role is a Member's level of access on a List.
type Role string

// The Roles a Member can have.
const (
	Owner  Role = "owner"
	Editor Role = "editor"
)

// RemovalReason is why an active membership ended.
type RemovalReason string

// The reasons a membership can end.
const (
	RemovalRemoved RemovalReason = "removed"
	RemovalLeft    RemovalReason = "left"
)

var (
	// ErrNotAMember is returned when the User has no active Role on the List.
	ErrNotAMember = errors.New("not a member of the list")
	// ErrFormerMember is returned by AccessIn when the User was a Member of the
	// List and was removed or left.
	ErrFormerMember = errors.New("no longer a member of the list")
	// ErrCannotRemoveOwner is returned when the Owner tries to remove themselves.
	ErrCannotRemoveOwner = errors.New("cannot remove the list owner")
	// ErrOwnerCannotLeave is returned when the Owner tries to leave their List.
	ErrOwnerCannotLeave = errors.New("the list owner cannot leave")
	// ErrMemberNotFound is returned when the target User is not an active Member of the List.
	ErrMemberNotFound = errors.New("member not found")
)

// Membership is one List a User is a Member of.
type Membership struct {
	ListID uuid.UUID
	Role   Role
}

// Member is one active Member of a List.
type Member struct {
	ListID   uuid.UUID
	UserID   uuid.UUID
	Role     Role
	JoinedAt time.Time
}

// ActiveEditor is an active Editor of a List.
type ActiveEditor struct {
	ListID uuid.UUID
	UserID uuid.UUID
}

// Service answers who is a Member of a List.
type Service struct {
	db         *pgxpool.Pool
	maxPerList int
}

// NewService returns a Service backed by db. maxPerList is how many Members a
// List can have, including the Owner; 0 means DefaultMaxPerList.
func NewService(db *pgxpool.Pool, maxPerList int) *Service {
	if maxPerList <= 0 {
		maxPerList = DefaultMaxPerList
	}
	return &Service{db: db, maxPerList: maxPerList}
}

// MaxPerList returns the configured maximum number of Members a List can have,
// including the Owner.
func (s *Service) MaxPerList() int {
	return s.maxPerList
}

// Grant makes userID a Member of listID with role, as of at, inside the
// caller's transaction tx. Joining is a numbered change (package changeseq),
// so the User's next sync pull brings the whole List. If userID was previously
// removed or left, their membership is reactivated cleanly.
func (s *Service) Grant(ctx context.Context, tx pgx.Tx, listID, userID uuid.UUID, role Role, at time.Time) error {
	seq, err := changeseq.Next(ctx, tx)
	if err != nil {
		return fmt.Errorf("membership: grant: %w", err)
	}
	if _, err := tx.Exec(ctx, `
		INSERT INTO list_members (list_id, user_id, role, joined_at, seq, removed_at, removal_reason)
		VALUES ($1, $2, $3, $4, $5, NULL, NULL)
		ON CONFLICT (list_id, user_id) DO UPDATE
		SET role = EXCLUDED.role, joined_at = EXCLUDED.joined_at, seq = EXCLUDED.seq,
			removed_at = NULL, removal_reason = NULL`,
		listID, userID, string(role), at, seq); err != nil {
		return fmt.Errorf("membership: grant: %w", err)
	}
	return nil
}

// RoleIn returns userID's active Role on listID inside the caller's transaction
// tx, or ErrNotAMember, so the answer holds for the rest of a change made under
// a lock the caller took on the List.
func (s *Service) RoleIn(ctx context.Context, tx pgx.Tx, listID, userID uuid.UUID) (Role, error) {
	return roleOf(ctx, tx, listID, userID)
}

// AccessIn returns userID's active Role on listID inside tx, ErrFormerMember
// if they were removed or left, or ErrNotAMember if they were never a Member.
func (s *Service) AccessIn(ctx context.Context, tx pgx.Tx, listID, userID uuid.UUID) (Role, error) {
	var role string
	var removed bool
	err := tx.QueryRow(ctx,
		"SELECT role, removed_at IS NOT NULL FROM list_members WHERE list_id = $1 AND user_id = $2",
		listID, userID).Scan(&role, &removed)
	switch {
	case errors.Is(err, pgx.ErrNoRows):
		return "", ErrNotAMember
	case err != nil:
		return "", fmt.Errorf("membership: access: %w", err)
	case removed:
		return "", ErrFormerMember
	}
	return Role(role), nil
}

// querier is a pool or a transaction.
type querier interface {
	Query(ctx context.Context, sql string, args ...any) (pgx.Rows, error)
	QueryRow(ctx context.Context, sql string, args ...any) pgx.Row
}

func roleOf(ctx context.Context, q querier, listID, userID uuid.UUID) (Role, error) {
	var role string
	err := q.QueryRow(ctx,
		"SELECT role FROM list_members WHERE list_id = $1 AND user_id = $2 AND removed_at IS NULL",
		listID, userID).Scan(&role)
	if errors.Is(err, pgx.ErrNoRows) {
		return "", ErrNotAMember
	}
	if err != nil {
		return "", fmt.Errorf("membership: role: %w", err)
	}
	return Role(role), nil
}

// Joined is a List a User is a Member of, and the change number (package
// changeseq) at which they joined it.
type Joined struct {
	ListID uuid.UUID
	Seq    int64
}

// JoinedIn returns every List userID is an active Member of, with when they
// joined it, read inside the caller's transaction tx.
func (s *Service) JoinedIn(ctx context.Context, tx pgx.Tx, userID uuid.UUID) ([]Joined, error) {
	rows, err := tx.Query(ctx, "SELECT list_id, seq FROM list_members WHERE user_id = $1 AND removed_at IS NULL", userID)
	if err != nil {
		return nil, fmt.Errorf("membership: joined: %w", err)
	}
	js, err := pgx.CollectRows(rows, func(row pgx.CollectableRow) (Joined, error) {
		var j Joined
		err := row.Scan(&j.ListID, &j.Seq)
		return j, err
	})
	if err != nil {
		return nil, fmt.Errorf("membership: joined: %w", err)
	}
	return js, nil
}

// Ended is a List a User stopped being a Member of, the change number at which
// their membership ended, and why.
type Ended struct {
	ListID uuid.UUID
	Seq    int64
	Reason RemovalReason
}

// EndedIn returns every List userID stopped being a Member of (removed by the
// Owner, or left by userID), ordered by change number then List ID, read inside
// the caller's transaction tx.
func (s *Service) EndedIn(ctx context.Context, tx pgx.Tx, userID uuid.UUID) ([]Ended, error) {
	rows, err := tx.Query(ctx, `
		SELECT list_id, seq, removal_reason
		FROM list_members
		WHERE user_id = $1 AND removed_at IS NOT NULL
		ORDER BY seq, list_id`, userID)
	if err != nil {
		return nil, fmt.Errorf("membership: ended: %w", err)
	}
	es, err := pgx.CollectRows(rows, func(row pgx.CollectableRow) (Ended, error) {
		var e Ended
		var reason string
		err := row.Scan(&e.ListID, &e.Seq, &reason)
		e.Reason = RemovalReason(reason)
		return e, err
	})
	if err != nil {
		return nil, fmt.Errorf("membership: ended: %w", err)
	}
	return es, nil
}

// Memberships returns every List userID is an active Member of, with their Role on it.
func (s *Service) Memberships(ctx context.Context, userID uuid.UUID) ([]Membership, error) {
	rows, err := s.db.Query(ctx,
		"SELECT list_id, role FROM list_members WHERE user_id = $1 AND removed_at IS NULL", userID)
	if err != nil {
		return nil, fmt.Errorf("membership: memberships: %w", err)
	}
	ms, err := pgx.CollectRows(rows, func(row pgx.CollectableRow) (Membership, error) {
		var m Membership
		var role string
		err := row.Scan(&m.ListID, &role)
		m.Role = Role(role)
		return m, err
	})
	if err != nil {
		return nil, fmt.Errorf("membership: memberships: %w", err)
	}
	return ms, nil
}

// MembersOf returns the active Members of each List in listIDs, ordered Owner
// first and then Editors by joined_at ascending.
func (s *Service) MembersOf(ctx context.Context, listIDs []uuid.UUID) (map[uuid.UUID][]Member, error) {
	return membersOf(ctx, s.db, listIDs)
}

// MembersOfIn is MembersOf inside the caller's transaction tx.
func (s *Service) MembersOfIn(ctx context.Context, tx pgx.Tx, listIDs []uuid.UUID) (map[uuid.UUID][]Member, error) {
	return membersOf(ctx, tx, listIDs)
}

// LockActiveEditorsIn locks and returns every active Editor on listIDs
// (user_id <> ownerID, removed_at IS NULL) in deterministic (list_id, user_id)
// order. The caller holds FOR UPDATE locks on those Lists.
func (s *Service) LockActiveEditorsIn(
	ctx context.Context, tx pgx.Tx, listIDs []uuid.UUID, ownerID uuid.UUID,
) ([]ActiveEditor, error) {
	if len(listIDs) == 0 {
		return nil, nil
	}
	rows, err := tx.Query(ctx, `
		SELECT list_id, user_id
		FROM list_members
		WHERE list_id = ANY($1) AND user_id <> $2 AND removed_at IS NULL
		ORDER BY list_id, user_id
		FOR UPDATE`, listIDs, ownerID)
	if err != nil {
		return nil, fmt.Errorf("membership: lock active editors: %w", err)
	}
	editors, err := pgx.CollectRows(rows, func(row pgx.CollectableRow) (ActiveEditor, error) {
		var e ActiveEditor
		err := row.Scan(&e.ListID, &e.UserID)
		return e, err
	})
	if err != nil {
		return nil, fmt.Errorf("membership: lock active editors: %w", err)
	}
	return editors, nil
}

func membersOf(ctx context.Context, q querier, listIDs []uuid.UUID) (map[uuid.UUID][]Member, error) {
	if len(listIDs) == 0 {
		return map[uuid.UUID][]Member{}, nil
	}
	rows, err := q.Query(ctx, `
		SELECT list_id, user_id, role, joined_at
		FROM list_members
		WHERE list_id = ANY($1) AND removed_at IS NULL
		ORDER BY CASE WHEN role = 'owner' THEN 0 ELSE 1 END, joined_at ASC, user_id ASC`, listIDs)
	if err != nil {
		return nil, fmt.Errorf("membership: members: %w", err)
	}
	ms, err := pgx.CollectRows(rows, func(row pgx.CollectableRow) (Member, error) {
		var m Member
		var role string
		err := row.Scan(&m.ListID, &m.UserID, &role, &m.JoinedAt)
		m.Role = Role(role)
		m.JoinedAt = m.JoinedAt.UTC()
		return m, err
	})
	if err != nil {
		return nil, fmt.Errorf("membership: members: %w", err)
	}
	out := make(map[uuid.UUID][]Member, len(listIDs))
	for _, m := range ms {
		out[m.ListID] = append(out[m.ListID], m)
	}
	return out, nil
}

func count(ctx context.Context, q querier, listID uuid.UUID) (int, error) {
	var n int
	if err := q.QueryRow(ctx, "SELECT count(*) FROM list_members WHERE list_id = $1 AND removed_at IS NULL", listID).Scan(&n); err != nil {
		return 0, fmt.Errorf("membership: count: %w", err)
	}
	return n, nil
}

// DefaultMaxPerList is how many Members a List can have, including the Owner.
const DefaultMaxPerList = 20

// ErrListFull is returned by Join when the List already has the most Members allowed.
var ErrListFull = errors.New("list is full")

// Join makes userID an Editor of listID, as of at, inside the caller's
// transaction tx, unless they are already a Member (then joined is false and
// nothing changes). It returns ErrListFull if the List already has the
// configured maximum number of Members. The caller holds a lock on the List,
// so two joins can't both take the last place.
func (s *Service) Join(ctx context.Context, tx pgx.Tx, listID, userID uuid.UUID, at time.Time) (joined bool, err error) {
	_, err = roleOf(ctx, tx, listID, userID)
	switch {
	case err == nil:
		return false, nil
	case !errors.Is(err, ErrNotAMember):
		return false, err
	}
	n, err := count(ctx, tx, listID)
	if err != nil {
		return false, err
	}
	if n >= s.maxPerList {
		return false, ErrListFull
	}
	return true, s.Grant(ctx, tx, listID, userID, Editor, at)
}

// Remove ends targetUserID's active Editor membership on listID, as of at,
// inside the caller's transaction tx. The caller holds a lock on the List and
// has verified the acting User owns it.
func (s *Service) Remove(ctx context.Context, tx pgx.Tx, listID, targetUserID uuid.UUID, at time.Time) error {
	role, err := roleOf(ctx, tx, listID, targetUserID)
	switch {
	case errors.Is(err, ErrNotAMember):
		return ErrMemberNotFound
	case err != nil:
		return err
	case role == Owner:
		return ErrCannotRemoveOwner
	}
	return endMembership(ctx, tx, listID, targetUserID, RemovalRemoved, at)
}

// Leave ends userID's active Editor membership on listID, as of at, inside
// the caller's transaction tx. The caller holds a lock on the List.
func (s *Service) Leave(ctx context.Context, tx pgx.Tx, listID, userID uuid.UUID, at time.Time) error {
	role, err := roleOf(ctx, tx, listID, userID)
	switch {
	case err != nil:
		return err
	case role == Owner:
		return ErrOwnerCannotLeave
	}
	return endMembership(ctx, tx, listID, userID, RemovalLeft, at)
}

func endMembership(
	ctx context.Context, tx pgx.Tx, listID, userID uuid.UUID, reason RemovalReason, at time.Time,
) error {
	seq, err := changeseq.Next(ctx, tx)
	if err != nil {
		return fmt.Errorf("membership: end: %w", err)
	}
	if _, err := tx.Exec(ctx, `
		UPDATE list_members
		SET removed_at = $3, removal_reason = $4, seq = $5
		WHERE list_id = $1 AND user_id = $2 AND removed_at IS NULL`,
		listID, userID, at, string(reason), seq); err != nil {
		return fmt.Errorf("membership: end: %w", err)
	}
	return nil
}
