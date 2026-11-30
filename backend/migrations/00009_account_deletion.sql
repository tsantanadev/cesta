-- Support User account deletion:
--   - deleted_list_tombstones records Lists hard-deleted when their Owner
--     deleted their account, so surviving Editors pull a deleted_by_owner
--     tombstone and pushes targeting those Lists are rejected with list_deleted.
--     Zero personal data of the deleted Owner is stored.
--   - deleted_auth_subjects holds the SHA-256 hash of a deleted User's
--     auth_subject for 1 hour (the maximum Firebase ID token lifetime) so
--     still-valid cached JWTs cannot auto-recreate the deleted User.

-- +goose Up
CREATE TABLE deleted_list_tombstones (
    list_id    uuid NOT NULL,
    user_id    uuid NOT NULL REFERENCES users (id) ON DELETE CASCADE,
    seq        bigint NOT NULL,
    deleted_at timestamptz NOT NULL,
    PRIMARY KEY (list_id, user_id)
);

CREATE INDEX deleted_list_tombstones_user_seq_idx ON deleted_list_tombstones (user_id, seq, list_id);
CREATE INDEX deleted_list_tombstones_deleted_at_idx ON deleted_list_tombstones (deleted_at);

CREATE TABLE deleted_auth_subjects (
    subject_hash bytea PRIMARY KEY,
    expires_at   timestamptz NOT NULL
);

CREATE INDEX deleted_auth_subjects_expires_at_idx ON deleted_auth_subjects (expires_at);

-- +goose Down
DROP TABLE deleted_auth_subjects;
DROP TABLE deleted_list_tombstones;
