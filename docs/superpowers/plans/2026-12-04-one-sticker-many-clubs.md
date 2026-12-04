# One sticker, many clubs — Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** One scratch-code scan clocks every club where the sticker is entered (same arrival time, one result per club); a clocked sticker cannot be entered again; club On / Off is automatic; join approval can merge into an existing record.

**Architecture:** All rules live in one new SQL file `sticker-many-clubs.sql` (appended to the `avilonx-update.sql` build after `join-duplicates`). The website, the Telegram function and the Flutter app read a new `results` array; the old top-level fields stay for old apps.

**Tech Stack:** PostgreSQL / Supabase (plpgsql), vanilla JS website, Deno edge function, Flutter 3.

**Spec:** `docs/superpowers/specs/2026-12-04-one-sticker-many-clubs-design.md`

## Global Constraints

- Live database first: check each function's live definition matches the repo before replacing it (`pg_get_functiondef`).
- `avilonx-update.sql` is built by `tools/build-update-sql.sh`; add `sticker-many-clubs` at the end of `FILES`.
- Old apps (1.1.1 and older) must keep working: keep the top-level result fields.
- One arrival time per scan: a single `v_now` for every insert.
- A member never sees another club's results or other members' details.
- App version 1.1.2 (versionCode 11) in `android-app.json` and `flutter-app/pubspec.yaml`.
- No model IDs in commits; commit trailer as in the session rules.

## Review Focus

1. Same sticker entered **twice for this member in the same club** (two races, both open) → both clocked, both listed.
2. One race **not yet released** while another is → the released one is clocked, the other shows "has not been released yet".
3. Entries **only in closed races** → today's single message (or the old receipt), not an empty `results`.
4. Re-entering a clocked sticker by **UPDATE** of an existing unclocked entry's barcode → refused; editing the remarks of the clocked entry itself → allowed.
5. Merge target that is the **member's own login's record already** (re-approve) or linked via `app_profiles.member_id` → refused with the "already has an AvilonX account" message.

---

### Task 1: Multi-club sticker clocking (SQL)

**Files:**
- Create: `sticker-many-clubs.sql`
- Modify: `tools/build-update-sql.sh:6` (append ` sticker-many-clubs`)
- Test: `tests/sql/checks.sql` (new DO block after the "Sticker clocking without choosing a race" block)

**Interfaces:**
- Produces: `public._member_sticker_clock_core(p_code text) RETURNS jsonb` — top-level fields as today from the first result, plus `results jsonb[]` of `{status, message, race_id, race, club_name, pigeon_ring, barcode, received_at_utc, receipt_id, flight_seconds, speed_m_per_min, distance_m, release_location, release_at_utc}`; first = accepted, then duplicate, then rejected, then club name.
- Produces: `public.submit_member_sticker_clock(p_code text)` writes one `member_sticker_log` row per element of `results` (club of each race); falls back to one row when `results` is absent (wrong code / locked).

- [ ] **Step 1: Failing test** — member with records in Club A and Club B; sticker `S1` entered in an open, released race of each; `submit_member_sticker_clock(<scratch of S1>)`:
  `ASSERT jsonb_array_length(r->'results') = 2`;
  `ASSERT (SELECT count(DISTINCT received_at_utc) FROM clock_events WHERE race_entry_id IN (a,b)) = 1`;
  second scan → both results `duplicate`; Club B race not released → that result `rejected` with `has not been released yet` and Club A still `accepted`; two `member_sticker_log` rows with the two club ids; a wrong code still counts one try.
- [ ] **Step 2:** `bash tests/sql/run.sh` → FAIL (results missing).
- [ ] **Step 3:** Implement: loop over all matching entries (same match and ORDER BY as today, no LIMIT, `FOR UPDATE OF e`), skip the `v_on` (Off) check, per-entry checks exactly as today, single `v_now := clock_timestamp() AT TIME ZONE 'UTC'` before the loop. When no entry is in an open race, keep today's single-entry answers. Redefine `submit_member_sticker_clock` with the log loop and the chat channel / `sent_at` as in chat-clock.sql.
- [ ] **Step 4:** `bash tests/sql/run.sh` → "All database checks passed".
- [ ] **Step 5:** Commit.

### Task 2: Sticker blocked after clocking (SQL)

**Files:** Modify `sticker-many-clubs.sql` (redefine `public.require_registered_race_barcode()`, same trigger); Test `tests/sql/checks.sql` (same block as Task 1).

- [ ] **Step 1: Failing test** — after the clocking in Task 1, inserting `S1` in a new race (any club) raises `%already clocked%Use a new sticker%`; updating `remarks` of the clocked entry succeeds; updating an unclocked entry's barcode to `S1` raises.
- [ ] **Step 2:** run → FAIL.
- [ ] **Step 3:** Add to the function (INSERT, or UPDATE where `barcode`/`race_id` changed): `EXISTS (clock_events c JOIN race_entries o ON o.id = c.race_entry_id WHERE o.barcode = NEW.barcode AND o.id IS DISTINCT FROM NEW.id)` → `Sticker % was already clocked on <Mon DD> in <race> (<club or "another club">). Use a new sticker.` (ERRCODE 23514).
- [ ] **Step 4:** run → PASS. **Step 5:** Commit.

### Task 3: Automatic On / Off (SQL)

**Files:** Modify `sticker-many-clubs.sql`; Test `tests/sql/checks.sql` (update the "Members in several clubs" block: the On/Off assertions become racing-status assertions).

**Interfaces:**
- `public.current_member_ids()` = every linked record (ignores `is_on`).
- `public.member_my_clubs()` clubs items gain `racing boolean`, `racing_race text`; `is_on` stays (= `racing`).
- `public.member_set_club_on(bigint, boolean)` → no-op (keeps the signature).
- Trigger `race_entries_zz_member_racing` AFTER INSERT: first not-closed entry of that member in that club, login with ≥ 2 clubs → `_push_queue(user, '<club> entered your bird', '<race>', 'pages/member/settings/index.html', 'racing-<member>-<race>')`.

- [ ] **Step 1: Failing test** — Club B member record without entries → `racing = false`; add an entry in an open Club B race → `racing = true`, `racing_race = 'B race'`; close the race → `racing = false` and the member can still read the closed race's entry (`SET LOCAL ROLE authenticated` select); `member_set_club_on(clubB,false)` does not raise and changes nothing; one push queued for the first entry only.
- [ ] **Step 2:** run → FAIL. **Step 3:** implement. **Step 4:** run → PASS. **Step 5:** Commit.

### Task 4: Merge on approval (SQL)

**Files:** Modify `sticker-many-clubs.sql` (`admin_join_requests` same_name items gain `member_id`, `has_account`; new `admin_decide_join_requests(p_ids bigint[], p_approve boolean, p_member_nos text[] DEFAULT NULL, p_merge_member_ids bigint[] DEFAULT NULL)`, drop the 3-argument version, grants); Test `tests/sql/checks.sql`.

- [ ] **Step 1: Failing test** — Club B has record `99` with the member's name and no login; approve with `p_merge_member_ids => ARRAY[<id of 99>]` → `member_links` row to record 99, no new member row, loft/location of 99 unchanged; a target linked to another login → raises `%already has an AvilonX account%`; a target in another club → raises; NULL target → creates as today.
- [ ] **Step 2:** run → FAIL. **Step 3:** implement (Member ID not required for merged items). **Step 4:** run → PASS. **Step 5:** Commit.

### Task 5: Website

**Files:** Modify `pages/member/clocking/page.js` (results boxes), `pages/member/settings/my-clubs.js` (status instead of switch), `pages/admin/members/join-requests.js` (merge radios, send `p_merge_member_ids`), `assets/css/app.css`; Create `assets/js/clock-results.js` (`clockResultsHTML(data) -> string`, pure, escapes text); Tests `tests/unit/clock-results.test.mjs`, `tests/browser/member-clubs.browser.cjs`, the member clock browser test.

- [ ] **Step 1: Failing tests** — `clockResultsHTML({results:[accepted A, duplicate C, rejected D]})` contains `✓`, `Club A`, `Already clocked`, `Club D`; one result → `''` (today's receipt is used). My clubs shows `Racing · B race` / `No race now`, no `[data-club-on]`. Join request with `same_name:[{member_id:70,member_no:'7',has_account:false}]` → radio `Merge with … (ID 7)`; choosing it hides the Member ID and sends `p_merge_member_ids:[70]`.
- [ ] **Step 2:** run → FAIL. **Step 3:** implement. **Step 4:** `npm test` and `node tests/browser/run-all.cjs` → all pass. **Step 5:** Commit.

### Task 6: Telegram reply

**Files:** Modify `supabase/functions/avilonx-telegram/index.ts` (`clockReply` lists `results` when there are 2+); Test `tests/unit/telegram-function.test.mjs`.

- [ ] **Step 1: Failing test** — two results → reply has `✓ Club A · Sunday Race`, `✓ Club B · Sunday Race` and one `Arrival` line; one result → today's text.
- [ ] **Step 2:** FAIL. **Step 3:** implement. **Step 4:** PASS. **Step 5:** Commit; deploy the function when SQL is run.

### Task 7: App 1.1.2

**Files:** Modify `flutter-app/lib/screens/clock.dart` (`showReceipt` sections per result), `flutter-app/lib/screens/settings.dart` (status, no switch), `android-app.json`, `flutter-app/pubspec.yaml`; Test `flutter-app/test/widget_test.dart`.

- [ ] **Step 1: Failing test** — `showReceipt` with two results shows both club names and `Pigeon clocked · 2 clubs`.
- [ ] **Step 2:** FAIL. **Step 3:** implement. **Step 4:** `flutter analyze` clean, `flutter test` pass. **Step 5:** Commit.

### Task 8: Ship

- [ ] Docs: `docs/FLUTTER-APP.md` and README note (one sticker, many clubs).
- [ ] Full test run (SQL, npm, browser, flutter). Push the branch; merge and run the SQL only when the owner says so.
