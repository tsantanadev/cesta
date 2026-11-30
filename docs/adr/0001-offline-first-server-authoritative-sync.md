# Offline-first sync with a server-authoritative, last-write-wins model

Members shop in supermarkets with poor signal, so the app must let them edit Lists and Items while offline. Each device keeps a local SQLite copy and an outbox of mutations. On reconnect it pushes the outbox to the server and pulls changes since its last cursor. The server is the single source of truth and resolves conflicts **last-write-wins per field**. A delete wins over concurrent edits. We chose this over CRDTs because it is predictable, easy to debug and enough for grocery-list data. Live sync (planned after MVP) only adds a server push of changes it has already applied, so the model doesn't change.

## Considered Options

- **CRDTs (e.g. Automerge/Yjs)**: rejected. Nothing is ever lost, but it brings heavy design and debugging cost and awkward server-side authorization for little user benefit.
- **Online-only**: rejected. Poor signal in stores makes it unusable.
- **Sync-as-a-service (PowerSync, ElectricSQL)**: not chosen for now, to keep the Go backend in control of authorization and avoid another vendor. Worth revisiting if hand-rolled sync becomes a burden.

## Consequences

- Every mutation carries a client-generated ID (for idempotent retries) and a timestamp, and every row carries a version/updated-at for cursoring.
- Authorization is re-checked on every pushed mutation. A device may hold mutations for a List the User was removed from, and those are rejected.

## Notes

- **2026-11-26 (#6):** Lists shipped online-only at first. The app caches the User's Lists so the Lists screen shows them offline, but creating, renaming, deleting and restoring a List need the network. List mutations move to the outbox with #7, which brings the outbox and sync. They already carry client-generated IDs, so creates retry idempotently.
- **2026-11-27 (#7):** Conflicts resolve last-write-wins per field in the order the server receives the mutations. The client timestamp each mutation carries is recorded only for diagnosis and never decides a conflict.
- **2026-11-27 (#7):** List mutations (create, rename, delete, restore) stay online-only for now. Contrary to the note above, #7 put only Item mutations in the outbox; moving List mutations there is left to #28.
- **2026-11-30 (#11):** Removing an Editor and leaving a List are online-only too: they change who may sync a List, so they don't fit the outbox. A change pushed after the User's membership ended is refused with `not_a_member`. The device then drops that List's pending changes, and the List's tombstone on the next pull says whether the User was removed (the app shows a Toast) or left (dropped silently).
- **2026-11-30 (#11):** An initial pull (no cursor) leaves out the tombstones of ended memberships, on every page of the initial pull, not just the first: until its last page, the pull hands out cursors of a second format (`v1i`, beside `v1`) that carry "still initial". Cursors stay opaque to devices. Known gap: a membership that ends between two pages of an initial pull sends no tombstone, so the device keeps whatever of that List it already pulled.
- **2026-11-30 (#11):** When an Editor's membership ends or starts again, the Items they added or checked and the history entries they cleared get a new change number. Devices that already hold them pull them again, with `formerMember` set or the name back. Devices take "former member" only from the server, never from their cached Members.
