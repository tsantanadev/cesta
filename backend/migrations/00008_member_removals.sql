-- Track ended memberships (removed by the Owner, or left by the Editor) on
-- list_members so sync pulls can emit a List tombstone with why they stopped
-- being a Member, sync pushes can distinguish a former Member (not_a_member)
-- from someone who was never a Member, and re-joining clears the removal.

-- +goose Up
ALTER TABLE list_members
    ADD COLUMN removed_at timestamptz,
    ADD COLUMN removal_reason text CHECK (removal_reason IN ('removed', 'left')),
    ADD CONSTRAINT list_members_removal_consistent
        CHECK ((removed_at IS NULL) = (removal_reason IS NULL));

-- +goose Down
ALTER TABLE list_members
    DROP CONSTRAINT list_members_removal_consistent,
    DROP COLUMN removal_reason,
    DROP COLUMN removed_at;
