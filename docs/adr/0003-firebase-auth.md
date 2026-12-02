# Firebase Auth as the identity provider

We need email + password and Google sign-in without hand-rolling security-critical auth. Firebase Auth is free at our starting scale, has first-class Flutter SDKs and pairs with our GCP hosting. The Go backend verifies Firebase ID tokens (JWTs) and, for in-app account deletion (#12), deletes the Firebase Auth user via Identity Toolkit — both strictly isolated inside the single auth/identity module while keeping Cesta's own User record keyed by an internal ID. Switching providers later (e.g. Zitadel or Ory) is therefore contained to that module plus a user migration.

## Considered Options

- **Auth0 / Clerk**: similar developer experience, but costs climb steeply with monthly active users.
- **Self-hosted Zitadel / Ory**: no lock-in, but adds operational burden we don't want at MVP.
