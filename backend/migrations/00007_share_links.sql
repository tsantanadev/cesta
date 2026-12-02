-- Share links (sharing module): a URL that lets any signed-in User who opens
-- it, and chooses Join, become an Editor of a List. Only the SHA-256 hash of
-- the token in the link is stored. A link expires at expires_at (7 days after
-- created_at); expiry is not stored. revoked_at is set when the Owner turns it
-- off (revoked_reason 'revoked') or makes a new one ('replaced').

-- +goose Up
CREATE TABLE share_links (
    id             uuid PRIMARY KEY DEFAULT uuidv7(),
    list_id        uuid NOT NULL REFERENCES lists (id) ON DELETE CASCADE,
    token_hash     bytea NOT NULL UNIQUE,
    created_by     uuid NOT NULL REFERENCES users (id) ON DELETE CASCADE,
    created_at     timestamptz NOT NULL,
    expires_at     timestamptz NOT NULL,
    revoked_at     timestamptz,
    revoked_reason text CHECK (revoked_reason IN ('revoked', 'replaced')),
    CHECK ((revoked_at IS NULL) = (revoked_reason IS NULL))
);

-- At most one link per List that isn't turned off (it may still have expired).
CREATE UNIQUE INDEX share_links_one_per_list_idx ON share_links (list_id) WHERE revoked_at IS NULL;

-- +goose Down
DROP TABLE share_links;
