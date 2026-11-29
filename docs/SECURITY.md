# FORM security

Scope: the iOS client (`ios/FORM/Networking`, `Coach`, `Privacy`, `Scan`) and how it relies on
the backend (`backend/`, contract in `contracts/openapi.json`). Last reviewed 2026-11-29. Nothing
here has had an external penetration test.

## 1. Assets

| Asset | Where it lives | Why it matters |
|---|---|---|
| Health and body data (profile, meals, weigh-ins, HealthKit reads) | iPhone; minimised daily summaries on the server only with consent | Sensitive health data (HealthKit rules, GDPR art. 9, US state health privacy laws) |
| Coach conversations and memory | Server; recent cache on iPhone | Free text that may contain health details |
| Food photos | Sent to server and OpenAI per scan | May show people or places |
| FORM session tokens | iOS Keychain | Account takeover |
| OpenAI API key | Server environment only | Spend and data exposure |
| JWT signing secret, database credentials | Server environment only | Full compromise |

## 2. Threat model

| # | Threat | Mitigation | Status |
|---|---|---|---|
| T1 | Network attacker reads or alters traffic | HTTPS only (ATS; `APIConfig` rejects `http` except localhost in debug builds), TLS 1.2 minimum on the URLSession, no HTTP cache, no cookies | Done. Certificate pinning not used, see 4 |
| T2 | Stolen or replayed Apple identity token | Random nonce per sign-in, SHA-256 sent to Apple, raw nonce checked by the server against the token's `nonce` claim; server verifies signature, issuer, audience and expiry against Apple's JWKS | Done (backend `security/apple.py`) |
| T3 | Stolen FORM tokens from a backup or another device | Keychain `kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly`, no access group, not synchronizable; tokens are never written to files, logs or UserDefaults | Done |
| T4 | Long-lived token abuse | 15-minute access JWT; 30-day rotating refresh token; reusing a rotated refresh token revokes the whole family; logout revokes the family; the client refreshes single-flight so parallel requests can't trigger reuse detection | Done |
| T5 | Tokens surviving an uninstall | Keychain outlives uninstall, so a missing install marker in UserDefaults wipes FORM's Keychain items on first launch | Done |
| T6 | Sign in with Apple revoked in Settings | Credential state checked at launch and `credentialRevokedNotification` observed; either signs the user out locally | Done |
| T7 | Account deletion leaves an Apple link | Server should exchange the authorization code at sign-in and call Apple's `/auth/revoke` on deletion (TN3194) | **Gap.** Backend has no exchange or revoke yet. Client code path is ready behind `BackendCapabilities.appleTokenRevocation`; the deletion screen tells Apple users how to remove FORM in Settings |
| T8 | Prompt injection (user text, stored memory, OCR, scanned images) | Server wraps all untrusted content in `<untrusted_data>` blocks and neutralises closing tags (`ai/untrusted.py`); tools are allowlisted, read-only or proposal-only, scoped to the caller; no SQL or arbitrary code tools; mutations need an explicit user accept with revision and expiry checks. Client never executes model output: Markdown is rendered inline only and links are stripped, proposals are shown as diffs, and applied profile changes are range-checked and cannot touch medical status fields | Done (server tests `test_injection.py`) |
| T9 | AI proposes unsafe or stale changes | Proposals expire; accept fails with 409 `stale_revision` or 410 if expired; client also refuses a profile change whose `from` no longer matches the device; protected fields (clearance, kidney, pregnancy, eating-disorder history, equation sex) are never applied | Done |
| T10 | Cost exhaustion or abuse | Per-user rate limits (120/min default, 12/min AI, 20/min auth per IP), per-user and global monthly AI budgets checked before any AI call, upload size limit (8 MB server, client sends about 1600 px JPEG under 4 MB), idempotency keys so retries don't charge twice | Done (server). Client honours `Retry-After` and doesn't retry budget errors |
| T11 | Cross-user access | Every query filters by the caller's user id; unknown or foreign ids return 404 | Done (`test_ownership.py`) |
| T12 | Sensitive data in logs or crash reports | Client never logs request or response bodies; no third-party analytics or crash SDKs; server logs ids and codes only | Done. Re-check before adding any SDK |
| T13 | Photo metadata leaks location | ImageIO re-encode drops EXIF and GPS before upload | Done |
| T14 | Data left on device after deletion | Deletion clears Keychain, consent, coach cache, offline queue, export temp files, SwiftData logs, profile file and app preferences | Done |
| T15 | Health data in iCloud | SwiftData `cloudKitDatabase: .none`; files excluded from backup; Keychain items device-only | Done |
| T16 | Debug features in release | Debug login, API override and diagnostics are `#if DEBUG` only; the server's `/v1/auth/dev` returns 404 unless `ENV=development` | Done |
| T17 | Consent bypass | Consent is enforced server-side on every AI call (`require_consent`), and the client pushes its consent before the first coach message or scan; revocation is applied locally first and queued if offline | Done |
| T18 | Jailbroken device reads app data | Out of scope for client controls; data protection classes limit exposure on a locked device | Accepted risk |

## 3. Key handling

- **OpenAI key**: server environment variable only (`OPENAI_API_KEY`). Never in Swift, the app
  bundle, Info.plist, logs, git, or CI artifacts. The app has no OpenAI SDK.
- **JWT secret**: server environment. Production refuses to start with the development default
  (`test_production_requires_real_jwt_secret`).
- **Apple keys**: identity tokens are verified with Apple's public JWKS. If token revocation is
  added, the Sign in with Apple private key (`.p8`) belongs in the server's secret store.
- **App Store Connect API key** (TestFlight): GitHub Actions secret, see `docs/INSTALL_ON_IPHONE.md`.

## 4. TLS

- App Transport Security stays on with no exceptions in release. Debug builds may talk to
  `http://localhost` or `*.local` through the debug override only; add
  `NSAppTransportSecurity > NSAllowsLocalNetworking` if a simulator needs it.
- Certificate pinning is not used: it complicates certificate rotation and gives little over ATS
  for this threat model. Revisit if the API moves behind a third-party CDN.

## 5. Client token flow

1. `SignInWithAppleButton` asks for no scopes. The app makes a 32-byte random nonce and sends its
   SHA-256 to Apple.
2. `POST /v1/auth/apple {identity_token, nonce}` returns `{access_token, refresh_token, expires_in, user_id}`.
3. Tokens go to the Keychain (`TokenStore`). `APIClient` (an actor) attaches the bearer token,
   refreshes it a minute before expiry or once on a 401, and shares one in-flight refresh between
   concurrent requests. A rejected refresh clears the session; a network failure keeps it.
4. Sign-out calls `POST /v1/auth/logout {refresh_token}` and clears the Keychain.

## 6. Requests, retries and offline

- Every mutation carries an `Idempotency-Key` (UUID, or `accept-<id>` style for decisions) that
  stays fixed across retries and offline replays.
- Retries: only idempotent methods or requests with an idempotency key, only for timeouts,
  transport errors, 429 and 502–504, at most 3 attempts with exponential backoff and jitter.
- `OfflineQueue` persists mutations made offline (rejections, memory edits, consent and sync
  updates) to a file with `completeFileProtectionUntilFirstUserAuthentication`, excluded from
  backup, replayed in order when the network returns, dropped after 8 failures or 14 days, and
  cleared on sign-out and deletion. Accepting a proposal is never queued: it needs a live check.

## 7. Rate limits and errors

The server returns `{"error": {"code", "message", "request_id", "details"}}`. The client maps
status and code to `APIError`, shows only short plain messages, and never shows raw server text
longer than 160 characters. `429` with `Retry-After` is honoured; `ai_budget_exceeded` is shown
as a monthly limit and not retried.

## 8. Open items

1. Apple token revocation on account deletion (T7), backend work plus flipping
   `BackendCapabilities.appleTokenRevocation`.
2. Confirm server retention of uploaded scan images.
3. Decide whether HealthKit-derived summaries may go to OpenAI under HealthKit rule 5.1.3 and
   the HealthKit agreement (see `docs/PRIVACY.md` section 2).
4. Add a server-side `GET` for the memory-enabled flag so the app can show the true state after
   a reinstall (today it is local, and the server state comes from the last `PATCH`).
5. External security review before public launch.
