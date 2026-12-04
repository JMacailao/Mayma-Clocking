# One sticker, many clubs — design

Approved 2026-12-04.

## Why

A member who races in several clubs often flies the **same bird in the same
race day** for each club (each club enters it with the **same sticker**). Today
one scan of the scratch code clocks **only one** of those races, so the bird
looks like it never arrived in the other clubs. The member also has to switch
clubs On / Off by hand, and a member who joins a club where the club already
has a record for them ends up with two records.

## Goals

1. **One scan clocks every club.** One arrival time is saved to every open race
   where that sticker is entered for this member, in every club. Each club gets
   its own clocking, notification and Clock log line, and its own result in the
   reply.
2. **Sticker blocked after clocking.** Once a sticker has a clocking in any race,
   no club can enter it in a new race.
3. **On / Off automatic.** A club is *Racing* while the member has a bird
   entered in one of its races that is not closed; otherwise *No race now*. No
   switch in Settings.
4. **One record per club, no duplicates.** When a member joins a club that
   already has a record for them, the club admin can merge the login into that
   record instead of creating a new one.

## Non-goals

- NFC tags in several clubs (a tag belongs to one bonded bird; unchanged).
- Changing how wrong codes are counted (10 tries, 30-minute pause: unchanged).
- Changing distances or loft locations of existing records.

## Anti-goals (a failure even if it "works")

- Two clubs getting **different arrival times** for one scan.
- A club seeing another club's result, race or member details.
- A member losing sight of their own past results.
- A merge that silently takes over a record that belongs to another login.

## Approaches considered

| Approach | Trade-off | Picked |
|---|---|---|
| **Server clocks every race in one call** (`_member_sticker_clock_core` loops over all matching entries, one `now()`) | One time for all clubs; works the same for the app, the website and Telegram (Telegram goes straight to the server) | ✅ |
| App sends one request per race | Different times per club; Telegram cannot do it; old apps miss clubs | ✗ |
| Copy the clocking to other clubs with a trigger after the first insert | Hidden side effects, hard to report per club in the reply | ✗ |

## Decisions (made with the owner)

- Same arrival time for every club; each club works out the speed from **its
  own** release time and distance.
- Reply lists **each club separately**: ✓ clocked (with flying time and speed),
  – already clocked (with its time), ✗ not clocked (with the reason).
- Sticker blocked after **any** clocking of it (any race, any club).
- Auto On when a club enters the bird; automatic Off when its races are done.
- Merge: the admin chooses **Merge with <name> (ID n)** or **Create a new
  member** when approving. The merged record **keeps the club's existing loft
  name and location** (so distances of past races stay the same).

## Design

### 1. Database

**Clocking — `_member_sticker_clock_core(p_code)`** (sticker-auto-race.sql
today). New behaviour:
- Find **all** entries of this login's member records (every club) whose sticker
  matches the code (same match as today: scratch code, or the sticker number for
  stickers without one).
- None found → today's wrong-code handling (tries, pause, "reference barcode"
  hint). Unchanged.
- One `v_now` for the whole scan. For each matching entry in a race that is
  **open** (released, accepting clocks — the same checks as today, per entry):
  - already clocked → `duplicate` with its receipt;
  - club does not allow chat clocking and the scan came by chat → `rejected`
    with today's message;
  - otherwise insert the clock event at `v_now` → `accepted` with the receipt
    details (`_clock_receipt_details`).
- Entries only in closed races: as today, the single "not open for clocking"
  (or the old receipt when it was clocked).
- **Return shape:** today's top-level fields stay, taken from the **first**
  result (accepted first, then duplicate, then rejected), so apps 1.1.1 and
  older keep working. New field `results`: an array, one object per race
  `{status, message, race_id, race, club_name, pigeon_ring, received_at_utc,
  receipt_id, flight_seconds, speed_m_per_min, distance_m, release_location}`.
  Top-level `status` is `accepted` if any race was accepted.
- **Logs:** `submit_member_sticker_clock` writes one Sticker log line **per
  race** in `results` (the club of each race), so each club's Clock log shows
  its own line.
- Notifications: unchanged — the existing clock-event triggers already notify
  per inserted clocking (so each club and the member are notified per race).

**Sticker blocked after clocking — `require_registered_race_barcode()`**
(sticker-barcodes.sql). On INSERT of an entry, or UPDATE that changes `barcode`
or `race_id`: refuse if a clock event exists for **another** entry with the
same sticker number:
`Sticker 00012326 was already clocked on Dec 7 in Sunday Race (Club A). Use a new sticker.`
(The club name is only shown when it is the same club; otherwise "another club",
like the NFC tag message in rfid-tag-in-use.sql.)

**Automatic On / Off.**
- `is_on` stops hiding anything: `current_member_ids()` returns **all** linked
  records (same as `current_member_all_ids()`). A club with no race simply has
  nothing to clock. *(My call: today Off hides the club's races and results; with
  automatic Off that would hide members' own past results.)*
- `member_my_clubs()` returns, per club, `racing` (true when the member has an
  entry in a race of that club that is not `closed`) and `racing_race` (the
  name of the next such race). `is_on` is kept in the table for old apps but no
  longer used.
- Auto On notice: a trigger on `race_entries` INSERT — when this is the
  member's **first** entry in a not-closed race of that club, and the member's
  login has more than one club, queue a push to the member's login:
  `Lipa Flyers entered your bird in Sunday Race.`
- `member_set_club_on()` stays (old apps call it) but does nothing and returns.

**Merge on approval — `admin_decide_join_requests(p_ids, p_approve,
p_member_nos, p_merge_member_ids bigint[] DEFAULT NULL)`**.
- For each request, a merge target (or null = create new as today).
- A target must be a member of **this club**, must not be linked to any login
  (`member_links.member_id` and `app_profiles.member_id`), else
  `Ben Reyes (ID 7) already has an AvilonX account. Choose Create a new member.`
- Merge = insert `member_links (user_id, club_id, member_id = target)`; the
  record keeps its Member ID, loft name, location, birds, entries and history.
  The request is marked approved with `member_id = target`.
- The Member ID box is not needed for a merged request.
- Still one login per club: `member_links` already has one row per
  `(user_id, club_id)`; keep it so.

### 2. Website

- **Member → Clock (pages/member/clocking/page.js):** after sending the code,
  show one box per race from `results` (✓ / – / ✗, club and race name, arrival
  time, flying time, speed, or the reason). One race → looks like today.
- **Member → Settings → My clubs:** the switches are replaced by a status per
  club: `● Racing · Sunday Race` or `○ No race now`. The "Keep at least one club
  On" rule and its message go.
- **Club admin → Member requests:** when the request has a same-name match,
  radio buttons: `Merge with Ben Reyes (ID 7)` (one per unlinked match) /
  `Create a new member` (default when there is no match). Matches that already
  have an account are listed without a radio, marked "has an account". The
  Member ID box is hidden when Merge is chosen. "Approve selected" sends each
  request's choice.

### 3. Telegram

`supabase/functions/avilonx-telegram`: the reply lists each race from
`results`:

```
Pigeon PH-2026-000123 clocked at 10:42:15 AM

✓ Club A · Sunday Race
   Flying 3:12:15 · 1,234.567 m/min
✓ Club B · Sunday Race
   Flying 3:07:15 · 1,198.330 m/min
– Club C · Already clocked 10:40:02 AM
```

One race → today's reply.

### 4. App (Flutter, version 1.1.2)

- The receipt shows one section per race from `results`; one race → today's
  receipt.
- My clubs (if shown in the app): status instead of the switch.
- Apps 1.1.1 and older: clocking still reaches every club (the server does it);
  their receipt shows the first race only.

## Tests

- **SQL (tests/sql/checks.sql):**
  - one scan clocks two clubs' races with the **same** `received_at_utc`;
  - a club that disallows chat is rejected only by chat;
  - a duplicate in one club does not stop the others;
  - wrong codes are counted once per scan;
  - a clocked sticker cannot be entered in a new race (any club), but editing
    other fields of its own entry still works;
  - `member_my_clubs()` racing / not racing; past results stay visible after the
    race closes;
  - merge links the login to the existing record (keeps ID, loft, location);
    refused when the record already has an account; create-new as today.
- **Browser:** the clock page per-club boxes; My clubs status; Member requests
  merge choice sends `p_merge_member_ids`.
- **Unit:** the Telegram reply for several races.
- **Flutter:** the receipt for one and several races.

## Left to the builder

- Exact wording of minor messages, kept in the style of the existing ones.
- Ordering of the per-race results (accepted first, then by club name).
- Whether the auto On notice is skipped for a member with one club only (yes,
  unless it turns out simpler to always send it).
