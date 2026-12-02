// Package sharing owns Share links: the Owner makes a link to a List, and any
// signed-in User who opens it and chooses Join becomes an Editor.
//
// Only the SHA-256 hash of a link's token is stored, so a link's URL is
// returned once, when it is made; the app that made it keeps it. A link
// expires ExpiresAfter it is made, by the Clock. A List has at most one link
// that isn't turned off: making a new one turns the previous one off.
//
// Who owns a List, and whether it is deleted, is asked of package lists;
// joining it goes through package membership, which enforces the Member limit.
package sharing

import (
	"context"
	"crypto/rand"
	"crypto/sha256"
	"encoding/base64"
	"errors"
	"fmt"
	"time"

	"github.com/google/uuid"
	"github.com/jackc/pgx/v5"
	"github.com/jackc/pgx/v5/pgxpool"

	"github.com/tsantanadev/cesta/backend/internal/identity"
	"github.com/tsantanadev/cesta/backend/internal/lists"
	"github.com/tsantanadev/cesta/backend/internal/membership"
	"github.com/tsantanadev/cesta/backend/internal/platform/clock"
)

// ExpiresAfter is how long a Share link works after it is made.
const ExpiresAfter = 7 * 24 * time.Hour

// DefaultHost is the domain Share links point at when the backend isn't told
// its own (local dev and tests): prod's. A link is
// https://<host>/join/<token>; the app opens these (iOS Associated Domains,
// Android App Links), and Firebase Hosting serves a fallback page for a
// browser without the app.
const DefaultHost = "cesta.tsantana.dev"

var (
	// ErrNotFound is returned for a token no Share link has.
	ErrNotFound error = sharingError("share link not found")
	// ErrRevoked is returned for a link the Owner turned off.
	ErrRevoked error = sharingError("share link turned off")
	// ErrReplaced is returned for a link the Owner made a newer one in place of.
	ErrReplaced error = sharingError("share link replaced")
	// ErrExpired is returned for a link more than ExpiresAfter old.
	ErrExpired error = sharingError("share link expired")
)

// Link is a Share link as it is made: its URL is known only then.
type Link struct {
	URL       string
	CreatedAt time.Time
	ExpiresAt time.Time
}

// State is whether a List has a Share link that works now, and until when.
type State struct {
	Active    bool
	ExpiresAt time.Time
}

// Preview is what the landing screen shows of the List a link is for.
type Preview struct {
	ListID        uuid.UUID
	ListName      string
	OwnerID       uuid.UUID
	OwnerName     string
	AlreadyMember bool
	// Stopped is why the link no longer works (ErrRevoked, ErrReplaced or
	// ErrExpired), or nil while it does.
	Stopped error
}

// Service manages Share links.
type Service struct {
	linkBase string
	db       *pgxpool.Pool
	clock    clock.Clock
	lists    *lists.Service
	members  *membership.Service
	users    *identity.Service
}

// NewService returns a Service backed by db whose links point at host (the
// environment's public domain; DefaultHost if empty), so a link is looked up
// by the environment that made it.
func NewService(host string, db *pgxpool.Pool, c clock.Clock, ls *lists.Service, members *membership.Service,
	users *identity.Service,
) *Service {
	if host == "" {
		host = DefaultHost
	}
	return &Service{linkBase: "https://" + host + "/join/", db: db, clock: c, lists: ls, members: members, users: users}
}

// MaxMembersPerList returns the configured maximum number of Members a List
// can have, including the Owner.
func (s *Service) MaxMembersPerList() int {
	return s.members.MaxPerList()
}

// Create makes a Share link to listID, which owner must own, turning off the
// List's previous one. It returns lists.ErrNotFound, lists.ErrNotOwner or
// lists.ErrDeleted.
func (s *Service) Create(ctx context.Context, owner, listID uuid.UUID) (Link, error) {
	token, hash, err := newToken()
	if err != nil {
		return Link{}, wrap("create", err)
	}
	now := s.clock.Now()
	link := Link{URL: s.linkBase + token, CreatedAt: now, ExpiresAt: now.Add(ExpiresAfter)}
	err = pgx.BeginFunc(ctx, s.db, func(tx pgx.Tx) error {
		if _, err := s.lists.LockOwnedLive(ctx, tx, owner, listID); err != nil {
			return err
		}
		if err := turnOff(ctx, tx, listID, replaced, now); err != nil {
			return err
		}
		_, err := tx.Exec(ctx, `
			INSERT INTO share_links (list_id, token_hash, created_by, created_at, expires_at)
			VALUES ($1, $2, $3, $4, $5)`, listID, hash, owner, link.CreatedAt, link.ExpiresAt)
		return err
	})
	if err != nil {
		return Link{}, wrap("create", err)
	}
	return link, nil
}

// Revoke turns off listID's Share link, which owner must own. Turning off a
// List with no link changes nothing. It returns lists.ErrNotFound,
// lists.ErrNotOwner or lists.ErrDeleted.
func (s *Service) Revoke(ctx context.Context, owner, listID uuid.UUID) error {
	err := pgx.BeginFunc(ctx, s.db, func(tx pgx.Tx) error {
		if _, err := s.lists.LockOwnedLive(ctx, tx, owner, listID); err != nil {
			return err
		}
		return turnOff(ctx, tx, listID, revoked, s.clock.Now())
	})
	return wrap("revoke", err)
}

// StateOf returns whether listID, which owner must own, has a Share link that
// works now. It returns lists.ErrNotFound, lists.ErrNotOwner or lists.ErrDeleted.
func (s *Service) StateOf(ctx context.Context, owner, listID uuid.UUID) (State, error) {
	var st State
	err := pgx.BeginFunc(ctx, s.db, func(tx pgx.Tx) error {
		if _, err := s.lists.OwnedLive(ctx, tx, owner, listID); err != nil {
			return err
		}
		err := tx.QueryRow(ctx,
			"SELECT expires_at FROM share_links WHERE list_id = $1 AND revoked_at IS NULL AND expires_at > $2",
			listID, s.clock.Now()).Scan(&st.ExpiresAt)
		switch {
		case errors.Is(err, pgx.ErrNoRows):
			return nil
		case err != nil:
			return err
		}
		st.Active, st.ExpiresAt = true, st.ExpiresAt.UTC()
		return nil
	})
	if err != nil {
		return State{}, wrap("state", err)
	}
	return st, nil
}

// Lookup returns the List the link with token is for, as userID would join
// it, with why the link stopped working if it did, changing nothing. It
// returns ErrNotFound or lists.ErrDeleted.
func (s *Service) Lookup(ctx context.Context, userID uuid.UUID, token string) (Preview, error) {
	var p Preview
	err := pgx.BeginFunc(ctx, s.db, func(tx pgx.Tx) error {
		var err error
		p, err = s.open(ctx, tx, userID, token, s.lists.Live)
		return err
	})
	if err != nil {
		return Preview{}, wrap("lookup", err)
	}
	return p, nil
}

// Join makes userID an Editor of the List the link with token is for, and
// returns its ID. A Member of the List gets it, and nothing changes, whatever
// the link's state. It returns ErrNotFound, ErrRevoked, ErrReplaced,
// ErrExpired, lists.ErrDeleted or membership.ErrListFull.
func (s *Service) Join(ctx context.Context, userID uuid.UUID, token string) (uuid.UUID, error) {
	var listID uuid.UUID
	err := pgx.BeginFunc(ctx, s.db, func(tx pgx.Tx) error {
		// The List's lock serializes joins, for the Member limit.
		p, err := s.open(ctx, tx, userID, token, s.lists.LockLive)
		if err != nil {
			return err
		}
		listID = p.ListID
		switch {
		case p.AlreadyMember:
			return nil
		case p.Stopped != nil:
			return p.Stopped
		}
		// A former Member rejoining shows by name again on what they added,
		// checked or cleared.
		return s.lists.ChangeMembershipIn(ctx, tx, listID, userID, func() (bool, error) {
			return s.members.Join(ctx, tx, listID, userID, s.clock.Now())
		})
	})
	if err != nil {
		return uuid.Nil, wrap("join", err)
	}
	return listID, nil
}

// open finds the link with token and its List, whose name listName reads (a
// plain read or a lock), and why the link stopped working if it did. A
// deleted List is lists.ErrDeleted.
func (s *Service) open(ctx context.Context, tx pgx.Tx, userID uuid.UUID, token string,
	listName func(context.Context, pgx.Tx, uuid.UUID) (string, error),
) (Preview, error) {
	l, err := findLink(ctx, tx, token)
	if err != nil {
		return Preview{}, err
	}
	p := Preview{ListID: l.listID, OwnerID: l.createdBy}
	if p.ListName, err = listName(ctx, tx, l.listID); err != nil {
		if errors.Is(err, lists.ErrNotFound) {
			return Preview{}, ErrNotFound
		}
		return Preview{}, err
	}
	// Read the link again now the List is read: with the lock, this waits out a
	// concurrent turn-off or replace, so a Join can't slip in on the old state.
	if l, err = findLink(ctx, tx, token); err != nil {
		return Preview{}, err
	}
	_, err = s.members.RoleIn(ctx, tx, l.listID, userID)
	switch {
	case err == nil:
		p.AlreadyMember = true
	case !errors.Is(err, membership.ErrNotAMember):
		return Preview{}, err
	}
	p.Stopped = l.stoppedAt(s.clock.Now())
	names, err := s.users.DisplayNamesIn(ctx, tx, []uuid.UUID{l.createdBy})
	if err != nil {
		return Preview{}, err
	}
	p.OwnerName = names[l.createdBy]
	return p, nil
}

// storedLink is a Share link as stored.
type storedLink struct {
	listID        uuid.UUID
	createdBy     uuid.UUID
	expiresAt     time.Time
	revokedAt     *time.Time
	revokedReason *turnOffReason
}

func findLink(ctx context.Context, tx pgx.Tx, token string) (storedLink, error) {
	var l storedLink
	err := tx.QueryRow(ctx,
		"SELECT list_id, created_by, expires_at, revoked_at, revoked_reason FROM share_links WHERE token_hash = $1",
		hashToken(token)).Scan(&l.listID, &l.createdBy, &l.expiresAt, &l.revokedAt, &l.revokedReason)
	if errors.Is(err, pgx.ErrNoRows) {
		return storedLink{}, ErrNotFound
	}
	return l, err
}

// stoppedAt returns why l doesn't work at now, or nil if it does. A link
// turned off after it expired counts as expired.
func (l storedLink) stoppedAt(now time.Time) error {
	if l.revokedAt != nil && l.revokedAt.Before(l.expiresAt) {
		if *l.revokedReason == replaced {
			return ErrReplaced
		}
		return ErrRevoked
	}
	if !now.Before(l.expiresAt) {
		return ErrExpired
	}
	return nil
}

// turnOffReason is why a link was turned off: share_links.revoked_reason.
type turnOffReason string

const (
	revoked  turnOffReason = "revoked"  // the Owner turned it off
	replaced turnOffReason = "replaced" // the Owner made a new one
)

// turnOff turns off listID's link that isn't already, for reason, as of at.
func turnOff(ctx context.Context, tx pgx.Tx, listID uuid.UUID, reason turnOffReason, at time.Time) error {
	_, err := tx.Exec(ctx,
		"UPDATE share_links SET revoked_at = $2, revoked_reason = $3 WHERE list_id = $1 AND revoked_at IS NULL",
		listID, at, string(reason))
	return err
}

// newToken returns a random token (256 bits, URL-safe) and its hash.
func newToken() (string, []byte, error) {
	b := make([]byte, 32)
	if _, err := rand.Read(b); err != nil {
		return "", nil, err
	}
	token := base64.RawURLEncoding.EncodeToString(b)
	return token, hashToken(token), nil
}

func hashToken(token string) []byte {
	h := sha256.Sum256([]byte(token))
	return h[:]
}

// sharingError is the type of this package's sentinel errors, so wrap passes
// them through.
type sharingError string

func (e sharingError) Error() string { return string(e) }

// wrap adds context to unexpected errors and passes sentinel errors (this
// package's, and those of lists and membership callers handle) through.
func wrap(what string, err error) error {
	if err == nil {
		return nil
	}
	if _, ok := errors.AsType[sharingError](err); ok {
		return err
	}
	for _, known := range []error{lists.ErrNotFound, lists.ErrNotOwner, lists.ErrDeleted, membership.ErrListFull} {
		if errors.Is(err, known) {
			return err
		}
	}
	return fmt.Errorf("sharing: %s: %w", what, err)
}
