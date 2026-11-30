package lists

import (
	"context"
	"time"

	"github.com/google/uuid"
	"github.com/jackc/pgx/v5"

	"github.com/tsantanadev/cesta/backend/internal/membership"
)

// ChangeKind says what a Change is.
type ChangeKind int

// The kinds of change.
const (
	// ItemChanged is an Item that was added or changed, or that arrives with
	// its List becoming visible.
	ItemChanged ChangeKind = iota + 1
	// ItemRemoved is an Item that was removed.
	ItemRemoved
	// ListDeleted is a List that was deleted; its Items go with it.
	ListDeleted
	// HistoryRecorded is an Item history entry that was recorded, or that
	// arrives with its List becoming visible.
	HistoryRecorded
)

// HistoryEntry is an Item that was bought on a List: checked, then cleared
// (Clear checked). It keeps the Item's ID and what it was when cleared.
type HistoryEntry struct {
	ItemID    uuid.UUID
	ListID    uuid.UUID
	Name      string
	Quantity  *string
	Unit      *string
	Note      *string
	ClearedBy uuid.UUID
	ClearedAt time.Time
}

// Change is one change a Member should see, at a place in the ordered
// stream of changes (package changeseq): its number Seq, then its ID to break
// ties (a List that becomes visible brings all its Items at one number).
type Change struct {
	Kind ChangeKind
	// ID is the Item's (also for HistoryRecorded), or for ListDeleted the List's.
	ID     uuid.UUID
	ListID uuid.UUID
	Seq    int64
	// OwnerID is set for ListDeleted: the User who owns the deleted List.
	OwnerID uuid.UUID
	// Item is set for ItemChanged.
	Item *Item
	// History is set for HistoryRecorded.
	History *HistoryEntry
}

// DeletedListTombstone is a List that disappeared because its Owner deleted
// their account, and the change number at which that happened.
type DeletedListTombstone struct {
	ListID uuid.UUID
	Seq    int64
}

// changesQuery lists, in order, every change past a position ($2, $3) to the
// Lists given by id ($1) with when the User joined each ($4), at most $5:
//   - an Item of a List that is not deleted, at the later of its own change
//     and the List becoming visible to them (joining it, or it being
//     restored), so a newly visible List arrives whole;
//   - a removed Item, at its removal;
//   - an Item history entry of a List that is not deleted, at the later of
//     its recording and the List becoming visible to them;
//   - a deleted List, at its deletion.
const changesQuery = `
WITH joined AS (
	SELECT j.id, j.joined_seq FROM unnest($1::uuid[], $4::bigint[]) AS j(id, joined_seq)
), vis AS (
	SELECT l.id, l.owner_id, l.deleted_at IS NOT NULL AS deleted, l.visible_seq,
		GREATEST(j.joined_seq, l.visible_seq) AS vseq
	FROM lists l JOIN joined j ON j.id = l.id
), changes AS (
	SELECT 'item' AS kind, i.id, i.list_id,
		CASE WHEN i.deleted_at IS NULL THEN GREATEST(i.seq, v.vseq) ELSE i.seq END AS pos,
		NULL::uuid AS owner_id
	FROM items i JOIN vis v ON v.id = i.list_id AND NOT v.deleted
	UNION ALL
	SELECT 'history', h.item_id, h.list_id, GREATEST(h.seq, v.vseq), NULL::uuid
	FROM item_history h JOIN vis v ON v.id = h.list_id AND NOT v.deleted
	UNION ALL
	SELECT 'list', v.id, v.id, v.visible_seq, v.owner_id FROM vis v WHERE v.deleted
)
SELECT c.kind, c.id, c.list_id, c.pos, c.owner_id, i.deleted_at IS NOT NULL,
	i.name, trim_scale(i.quantity)::text, i.unit, i.note,
	i.added_by, i.added_at, i.checked_by, i.checked_at, i.updated_at,
	h.name, trim_scale(h.quantity)::text, h.unit, h.note, h.cleared_by, h.cleared_at
FROM changes c
LEFT JOIN items i ON c.kind = 'item' AND i.id = c.id
LEFT JOIN item_history h ON c.kind = 'history' AND h.item_id = c.id
WHERE (c.pos, c.id) > ($2, $3)
ORDER BY c.pos, c.id
LIMIT $5`

// ChangesIn returns, read inside the caller's transaction tx, at most limit
// changes past (afterSeq, afterID) to the Lists the User joined, in order.
// joined comes from package membership.
func (s *Service) ChangesIn(
	ctx context.Context, tx pgx.Tx, joined []membership.Joined, afterSeq int64, afterID uuid.UUID, limit int,
) ([]Change, error) {
	ids := make([]uuid.UUID, 0, len(joined))
	seqs := make([]int64, 0, len(joined))
	for _, j := range joined {
		ids, seqs = append(ids, j.ListID), append(seqs, j.Seq)
	}
	rows, err := tx.Query(ctx, changesQuery, ids, afterSeq, afterID, seqs, limit)
	if err != nil {
		return nil, wrap("changes", err)
	}
	out, err := pgx.CollectRows(rows, func(row pgx.CollectableRow) (Change, error) {
		var (
			c                  Change
			kind               string
			ownerID            *uuid.UUID
			removed            *bool
			itemName           *string
			it                 Item
			addedBy            *uuid.UUID
			addedAt, updatedAt *time.Time
			// The history entry's columns, all null unless kind is "history".
			entryName *string
			entry     HistoryEntry
			clearedBy *uuid.UUID
			clearedAt *time.Time
		)
		if err := row.Scan(&kind, &c.ID, &c.ListID, &c.Seq, &ownerID, &removed,
			&itemName, &it.Quantity, &it.Unit, &it.Note,
			&addedBy, &addedAt, &it.CheckedBy, &it.CheckedAt, &updatedAt,
			&entryName, &entry.Quantity, &entry.Unit, &entry.Note, &clearedBy, &clearedAt); err != nil {
			return Change{}, err
		}
		switch {
		case kind == "list":
			c.Kind = ListDeleted
			c.OwnerID = deref(ownerID)
		case kind == "history":
			c.Kind = HistoryRecorded
			entry.ItemID, entry.ListID, entry.Name = c.ID, c.ListID, deref(entryName)
			entry.ClearedBy, entry.ClearedAt = deref(clearedBy), deref(clearedAt).UTC()
			c.History = &entry
		case removed != nil && *removed:
			c.Kind = ItemRemoved
		default:
			c.Kind = ItemChanged
			it.ID, it.ListID, it.Name = c.ID, c.ListID, deref(itemName)
			it.AddedBy, it.AddedAt, it.UpdatedAt = deref(addedBy), deref(addedAt).UTC(), deref(updatedAt).UTC()
			if it.CheckedAt != nil {
				at := it.CheckedAt.UTC()
				it.CheckedAt = &at
			} else {
				it.CheckedBy = nil
			}
			c.Item = &it
		}
		return c, nil
	})
	if err != nil {
		return nil, wrap("changes", err)
	}
	return out, nil
}

// DeletedListTombstonesIn returns every List hard-deleted by its Owner's
// account deletion that userID was an active Editor of, ordered by change
// number then List ID, read inside the caller's transaction tx.
func (s *Service) DeletedListTombstonesIn(
	ctx context.Context, tx pgx.Tx, userID uuid.UUID,
) ([]DeletedListTombstone, error) {
	rows, err := tx.Query(ctx, `
		SELECT list_id, seq
		FROM deleted_list_tombstones
		WHERE user_id = $1
		ORDER BY seq, list_id`, userID)
	if err != nil {
		return nil, wrap("deleted list tombstones", err)
	}
	out, err := pgx.CollectRows(rows, func(row pgx.CollectableRow) (DeletedListTombstone, error) {
		var t DeletedListTombstone
		err := row.Scan(&t.ListID, &t.Seq)
		return t, err
	})
	if err != nil {
		return nil, wrap("deleted list tombstones", err)
	}
	return out, nil
}

// HasDeletedListTombstoneIn reports whether listID has a deleted_list_tombstones
// entry for userID inside tx.
func (s *Service) HasDeletedListTombstoneIn(
	ctx context.Context, tx pgx.Tx, userID, listID uuid.UUID,
) (bool, error) {
	var exists bool
	if err := tx.QueryRow(ctx,
		"SELECT EXISTS (SELECT 1 FROM deleted_list_tombstones WHERE list_id = $1 AND user_id = $2)",
		listID, userID).Scan(&exists); err != nil {
		return false, wrap("deleted list tombstone", err)
	}
	return exists, nil
}

func deref[T any](p *T) T {
	var zero T
	if p == nil {
		return zero
	}
	return *p
}
