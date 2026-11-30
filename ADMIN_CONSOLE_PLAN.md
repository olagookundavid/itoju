# Itoju Admin Console Plan

**Goal:** A web console for the team to manage in-app content, read user feedback, and see how the app is used, without ever exposing an individual person's health data.

**Stack today:** Flutter app (local-first, Drift) ↔ Go API (`httprouter`, raw SQL, Postgres on Koyeb). Migrations are plain SQL in `Itoju_backend/internal/sql/migrations` (latest `045`).

---

## 0. What the codebase already gives us (and what it doesn't)

| Already there | Missing |
|---|---|
| `users.isAdmin` column and `User.IsAdmin` | A way to log in to the console safely (see 2.1) |
| `RequireAdminUser` middleware | CORS middleware: `Config.Cors.TrustedOrigins` exists but **nothing reads it**, so a browser app on another origin is blocked |
| `/v1/resources` GET public; POST/PUT/DELETE admin-only | Image upload for resources (only an `image_url` string today) |
| `expvar` counters (`total_requests_received`, `legacy_requests`, ...) | A way to read them without server shell access |
| `scripts/tester_activity.sql` (per-account activity) | Any feedback table or in-app feedback form |
| Server-stamped `server_updated_at` on every synced row | An **app-version signal**: the app sends no version header, so the server cannot tell 1.4.1 from 1.2.0 |

**Two facts that shape every metric:**
1. **The app is local-first.** The server only sees signed-in accounts that synced. People on "Continue without an account" are invisible. Every number in the console is "of synced accounts", and the UI must say so.
2. **Auth tokens last 90 days** (`AuthTokenTTL`). Fine for phones, too long for an admin session.

---

## 1. Principles (non-negotiable)

1. **No individual health data in the console.** Counts, rates and trends only. No page lists a person's symptoms, cycle, medications or measurements. Support lookups show account status, never entries.
2. **Small-cohort suppression.** Any breakdown with fewer than 5 accounts in a bucket shows "<5". With a small tester pool this prevents re-identification.
3. **Every admin action is audit-logged** (who, what, when, target). Reads of the user list included.
4. **Least privilege by role.** Not every admin can delete or see accounts.
5. **No third-party analytics SDK** in the app. Metrics come from the server database and one new app header.

---

## 2. Architecture

```
 Browser (Admin SPA, own origin, e.g. admin.itoju.app)
        │  HTTPS, httpOnly session cookie
        ▼
 Go API (same service)   /v1/admin/*   ← new route group, own middleware
        │   • RequireAdminSession (not the 90-day app token)
        │   • RequireRole(owner|support|editor)
        │   • audit log wrapper
        ▼
 Postgres: + admin_audit_log, feedback, admin_sessions (or token scope), app_events (counters)
```

**Decision: extend the existing Go service, not a second backend.** One DB, one deploy, reuse models and the rate limiter. The admin routes live under `/v1/admin/` and are isolated by middleware, so a bug in a user route cannot grant admin access.

**Decision: separate SPA, not part of the Flutter app.** Recommended: React + Vite + TypeScript, TanStack Query, a table library, Recharts or similar for charts. Hosted as a static site (Cloudflare Pages / Netlify / Koyeb static), on its own origin.

### 2.1 Admin authentication

- Reuse `/v1/login` credentials, but add `POST /v1/admin/login` that: requires `isAdmin`, issues a **new token scope `admin`** with a **12-hour TTL**, sets it as an `httpOnly; Secure; SameSite=Strict` cookie. Never `localStorage`.
- **2FA (TOTP)** required for admins: new `admin_totp_secret` column, enrol on first login. This is the one control I would not skip, because an admin account reaches every aggregate and all content.
- Add CORS middleware that reads `TrustedOrigins` (allowlist exact admin origin, `Allow-Credentials: true`, no wildcard). This also finally makes the existing config field do something.
- Rate-limit `/v1/admin/login` with the existing `authLimit`, plus lockout after N failures.
- Roles: add `admin_role` (`owner`, `support`, `editor`) alongside `isAdmin`. `isAdmin=true` with a null role is treated as no access to the console (fail closed).

| Role | Resources/content | Feedback | Metrics | Account lookup | Delete account | Admin users |
|---|---|---|---|---|---|---|
| owner | yes | yes | yes | yes | yes | yes |
| support | read | yes | yes | yes | no | no |
| editor | yes | read | no | no | no | no |

### 2.2 Data model additions (new migrations `046+`)

```sql
-- 046_admin_console.sql (sketch)
ALTER TABLE users ADD COLUMN admin_role TEXT
  CHECK (admin_role IN ('owner','support','editor'));
ALTER TABLE users ADD COLUMN admin_totp_secret TEXT;       -- encrypted at rest

CREATE TABLE admin_audit_log (
  id BIGSERIAL PRIMARY KEY,
  at TIMESTAMPTZ NOT NULL DEFAULT now(),
  admin_id UUID NOT NULL REFERENCES users(id),
  action TEXT NOT NULL,            -- e.g. 'resource.update', 'feedback.status'
  target TEXT,                     -- id of the thing touched
  ip INET
);

CREATE TABLE feedback (
  id BIGSERIAL PRIMARY KEY,
  created_at TIMESTAMPTZ NOT NULL DEFAULT now(),
  user_id UUID REFERENCES users(id) ON DELETE SET NULL, -- nullable: allow anonymous
  category TEXT NOT NULL CHECK (category IN ('bug','idea','praise','other')),
  message TEXT NOT NULL CHECK (char_length(message) BETWEEN 1 AND 2000),
  contact_ok BOOLEAN NOT NULL DEFAULT false,            -- may we email them back
  app_version TEXT, platform TEXT, os_version TEXT, device_model TEXT,
  status TEXT NOT NULL DEFAULT 'new' CHECK (status IN ('new','read','resolved','spam')),
  admin_note TEXT
);
```

Feedback must **never** attach health entries or logs. Delete-account must cascade/null `feedback.user_id` and is covered by the existing `delete_account_db_test.go` pattern.

Resources: add `sort_order INT`, `published BOOLEAN` (so you can draft/unpublish) and `updated_at`. Keep `GET /v1/resources` backward-compatible (unknown fields are ignored by old apps; filter on `published`, order by `sort_order`).

---

## 3. Phases

### Phase A: foundation (backend only, ~3-4 days)

1. CORS middleware using `TrustedOrigins` (+ test).
2. Migration `046`: admin role, TOTP secret, audit log, feedback table, resource columns.
3. `/v1/admin/login`, logout, TOTP enrol/verify, `admin` token scope with 12h TTL, `RequireAdminSession`, `RequireRole`.
4. Audit-log wrapper applied to every `/v1/admin/*` mutating route (and account lookups).
5. Tests: role matrix (table-driven), session expiry, an admin-scope token cannot call user routes and a user token cannot call admin routes, CORS rejects unknown origins.
6. Bootstrap: a CLI/`make` target to promote one email to `owner` (no self-serve admin creation).

**Done when:** an owner can log in with TOTP from a browser origin and hit a protected ping route; every other case is rejected and logged.

### Phase B: first useful console (~1 week, the "Phase 1" we agreed on)

**B1. Resources manager.** List, create, edit, delete, reorder, publish/unpublish, tags, image upload.
- Image upload: simplest is to accept an image URL; better is upload to object storage (S3/R2) via a signed URL and store the URL. Decide before building (see Open questions).
- Reuses existing handlers; adds `PATCH` for order/publish.

**B2. Feedback inbox.**
- Backend: `POST /v1/feedback` (authed or anonymous, rate-limited, 2000-char cap, spam check), `GET/PATCH /v1/admin/feedback`.
- Console: inbox list with filters (status, category, version, platform), search, detail pane, status buttons, internal note, "reply by email" `mailto:` shown only when `contact_ok`.
- **App (ships in 1.5):** Settings > "Send feedback" page: category chips, message, "OK to email me back" switch, a plain note that nothing from the diary is sent. App version/platform are attached automatically.

**B3. Overview dashboard.** Read-only endpoints under `/v1/admin/metrics/*`, each backed by one SQL query (turn `tester_activity.sql` ideas into views):
- Signups per day/week (users.created_at).
- DAU/WAU/MAU = distinct accounts with a synced row in the window (`server_updated_at`).
- Retention at day 1/7/30 by signup week.
- Feature adoption: share of active accounts that logged each type (symptoms, sleep, BP, water, ...) in 30 days.
- Reminder adoption: accounts with a synced med reminder (check-ins and water are device-local, see Phase C).
- Every card carries the caption "synced accounts only" and applies <5 suppression.
- Cache results (5-10 min) so the dashboard cannot hammer the DB.

**B4. App-version signal (needed for the version split and more).** Mobile sends `X-App-Version` / `X-Platform` on every request via the Dio interceptor; server keeps `last_seen_version`, `last_seen_at`, `platform` on the user (one cheap upsert per auth, throttled to once/hour). Ships in **1.5**; until most users update, the version split is incomplete and says so. This also tells us when the legacy `1.1.x` sync specs can be retired.

**Done when:** an editor can publish a resource that appears in the app, a feedback submitted from the app shows in the inbox, and the dashboard renders real numbers with suppression.

### Phase C: engagement and operations (~1-2 weeks, after B is live)

- **Tester/cohort report:** `tester_activity.sql` as a page, with CSV export (owner/support only; shows counts per day, no values).
- **Notification effectiveness:** check-ins and water reminders schedule on the device, so the server cannot see them fire. Add an **opt-in-only, content-free counter** the app uploads (e.g. `water_reminders_enabled`, `checkins_enabled`) as synced settings. Anything beyond "is it enabled" needs a fresh privacy-policy review.
- **Content CMS:** move `kMorningMessages` / `kEveningMessages` / `kWaterMessages` and symptom/condition catalogs to server-served, versioned content that the app caches and falls back to its bundled copy. Large change; do only after B proves useful.
- **Account support:** search by email, show created date, activated, last sync, version, platform. Actions: resend activation, trigger password reset, process a deletion request (owner only, double-confirm, audit-logged). **No entries shown.**
- **System health:** sync error rates, requests/min, rate-limit hits, `legacy_requests`. Expose the existing `expvar` data through an admin-authenticated endpoint instead of leaving it open.

### Phase D: later

Announcements/in-app banners, minimum-version "please update" prompt, feature flags, subscription views (when sync becomes paid).

---

## 4. Privacy and compliance checklist

- [ ] Privacy policy (`docs/privacy-policy.html`) updated: feedback collection, app-version/platform telemetry, aggregate usage analytics, retention period.
- [ ] Play **Data safety** form updated to match (feedback = "user content"; app version/platform = "app info").
- [ ] Feedback retention rule (e.g. delete resolved items after 12 months) implemented as a scheduled job.
- [ ] Delete-account removes or de-links the user's feedback (`ON DELETE SET NULL`) and the audit log keeps only the admin's id, never a deleted user's data.
- [ ] Rotate the Koyeb DB password (still pending in `ARCHITECTURE_AND_DECISIONS.md`). **Do this before the console exists**, since an admin surface raises the stakes of a leaked credential.
- [ ] Admin accounts: unique passwords, TOTP, no shared logins.

---

## 5. Testing and rollout

- Backend: DB-backed tests in the existing `*_db_test.go` style for feedback, audit log, metrics queries (including <5 suppression) and role matrix.
- Metrics SQL: test against seeded data with known answers (the repo already does this for analytics equivalence).
- SPA: component tests for the role-gated navigation; one Playwright smoke test (login with TOTP, edit a resource, triage a feedback item) against a local backend.
- Rollout order: **backend (Phase A + feedback + resource columns) deploys first**, then SPA, then app 1.5 with the feedback form and version header. This ordering matters: old apps keep working because every new field is additive.

---

## 6. Open questions (need your call)

1. **Domain and hosting** for the SPA (e.g. `admin.<yourdomain>`) and where it runs. Controls the CORS allowlist and cookie settings.
2. **Resource images:** paste-a-URL (fast) or upload to object storage (better, needs an S3/R2 bucket)?
3. **Team size:** is it just you at first? If so, I would ship `owner` only and add `support`/`editor` when a second person joins.
4. **Anonymous feedback:** allow people without an account to submit, or signed-in only? (Anonymous gets more feedback, also more spam.)
5. **Feedback replies:** `mailto:` link only, or send replies from the console via the existing Resend mailer?

## 7. Suggested order

1. Rotate DB password (independent, do now).
2. Phase A.
3. B1 + B2 backend and SPA shell.
4. B3 dashboard.
5. App 1.5: feedback form + version header (B2/B4 client side).
6. Phase C items in the order of whatever you find yourself wishing for most.
