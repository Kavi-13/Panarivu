# Payment confirmation and a Reconcile screen: notes (2026-12-19)

**Owner decision (2026-12-20): Gmail OAuth, reversing 2026-12-19's "no email".** Built on
branch `feature/month-money` (not released): Reconcile screen + Gmail (`gmail.readonly`) as the
evidence source. Problems below still stand and were accepted knowingly. The notification
listener remains the better primary signal and can feed the same `Reconciler` later.

~~Owner decision (2026-12-19): no email.~~ (superseded)

## Reconcile v2 design (owner-approved 2026-12-20)

**When it checks.** On return to the app (after paying in the UPI app) when something is
pending, and when Reconcile opens; at most once per 2 minutes. Android cannot reliably run a
job exactly 5 minutes later in the background, so "check on return" replaces a timer.

**Settings → Bank mail sync** (`lib/views/bank_mail_settings_view.dart`, owner-approved
2026-12-20). Off by default. On/off switch; Gmail account connect/disconnect; **sender mail
IDs** as comma-separated values (first switch-on fills `alerts@hdfcbank.bank.in`); **self
transfers** (own names / UPI IDs, comma-separated); **Sync from** date (first switch-on: 7 days
ago; clamped to the 3-month floor and today); last sync time with what it did
("N confirmed · N saved as Unknown · N self transfers skipped") and Sync now. Lists live in
`mail_lists(list, value)`; switch, dates in `settings` (`MailSettings`).

**Gmail query.** `{from:a from:b} after:<epoch s> before:<epoch s>` — only the configured
senders, no keyword search, no learning. Epoch seconds keep the window exact. Searched in
7-day chunks with a 1-day overlap; later syncs start from last sync − 1 day.

**Matching** (`lib/models/reconcile/reconciler.dart`):
* same amount in paise; mail received −2 to +30 min from pay time (pay time = the entry's app
  ref `BT<µs>`, `Entry.paidAt`); day-only entries match on the day but auto-confirm only by ref;
* auto knock-off: amount + time + (UPI ref, or UPI ID from the scanned QR matched against the
  mail's possibly masked ID — `*********rge2@okpayaxis` ↔ `euronetrecharge2@okpayaxis`: same
  handle, visible tail ≥3 chars — or payee name similarity);
* amount + time only → one-tap confirm; failed mail → suggestion only;
* a **late** mail (after +30 min, on the payment's day or the next, same amount) → one-tap
  suggestion, never auto and never an Unknown entry while the payment is pending (that would
  count the money twice). Pending payments come from the repository (floor..today), not
  the month on screen;
* "It failed" on a suggested **success** mail deletes the payment and saves that mail as an
  Unknown entry in the same transaction (money did leave; the next sync may not read it);
* same-amount payments to the same payee form a group: paired in time order only when the
  group has as many mails as payments; otherwise nothing is guessed.

**No duplicate knock-off.** Every used mail id is stored (`used_mails`) and never used again.
Owner's example: two ₹50 payments; mail 1 confirmed payment 1, so it can never confirm
payment 2 in any later check.

**Unknown tab.** A successful debit/credit mail that no saved entry explains (same direction
+ amount: a single entry covers its day to the next day, a bulk batch the day before its first
day to the day after its last; if both sides carry a UPI ref, only an equal ref explains):
* mail **younger than 1 hour** → "New · last hour" list (the payment may still be entered by
  hand): tag a category / income source / repayment from a person, or Ignore;
* **older than 1 hour** → saved automatically as an entry in category **Unknown** (expense,
  Want; or income) with the parsed amount, date, payee, UPI ID and ref. They show in the
  Unknown tab; retag (credit: income or repayment — atomic delete + insert) or Delete.
* **self transfer** → skipped (and never read again, so it is strict): a name must equal the
  whole payee name ignoring case, dots, spaces and word order ("Kaviraj P.R" ≠ "KAVIRAJ S");
  a UPI ID must match exactly or show ≥4 characters of a masked ID on the same handle.
* a mail a **saved entry** explains is marked used and, if the entry has no ref, the entry
  gets the mail's bank ref (one transaction), so one entry never explains a second mail.
Entries and their mail ids are written in one transaction (`updateEntries(usedMails:)`).
Adding a sender or disconnecting Gmail resets coverage: the next sync reads from "Sync from".
A Gmail window that returns 300 ids is split and read again. Every handled mail id goes to `used_mails` so it is never fetched again, including mails that
are not payments (OTPs, offers) and failed mails.

**Storage (schema v7).** `used_mails(message_id, mail_at)` — the mail's own received date —
and `mail_lists(list, value)` (senders, self). No raw mail text, ever; Unknown entries keep
only parsed fields. **3-month rule**
(`MailRetention`): keep ids of the current month + 3 previous months; when a month drops out its
ids are deleted and the scan floor (`settings: reconcile.floor`) moves to the start of the
oldest kept month; Gmail is never searched before the floor. A backup restore clears
`used_mails` and sets the floor to now; floor, last sync and covered-from are device state and
are not exported.

**Parser** (`lib/models/reconcile/payment_email.dart`) handles HDFC's current debit layout
(owner's real mail: masked VPA, payee in brackets, 8-digit ref `00296114` with leading zeros),
the legacy layout, the HTML credit layout ("Sender: NAME (VPA: …)"), refs of 6–22 digits,
skips ₹1–2 verification credits, OTPs, offers.

### Setup the owner must do (not possible from code)

1. Google Cloud project → enable **Gmail API**.
2. OAuth consent screen: External, add scope `gmail.readonly`, add test users (≤100 while unverified).
3. Credentials: **Android** client (package `com.kavi.budget_tracker`, release SHA-1 of the `7786bf0e…`
   cert, plus the debug SHA-1 for dev) and a **Web** client.
4. CI: add the Web client id as the repository secret `GMAIL_WEB_CLIENT_ID` (the Android
   workflow passes it as `--dart-define`). Local: `--dart-define=GMAIL_WEB_CLIENT_ID=<web client id>`. Without it the screen shows
   "not set up in this build" and works manually.
5. Before a public release: Google verification of the restricted scope + yearly CASA assessment,
   privacy policy, Play Data safety form (email read on device, not shared). [cost not verified]

### Research (2026-12-20, sources in the session report)

* Only HDFC and Axis alert senders are publicly verifiable; RBI's `.bank.in` move changed
  sender domains in different shapes, so the owner types the senders (no guessing, no learning).
* From Jan 2027 HDFC, ICICI, Canara stop SMS for small UPI amounts; email becomes the record.
* No public failed-UPI email template was found; refunds arrive as normal credits.

### Not verified yet

* Four real HDFC mails (3 debits, 1 credit) are tests. Other banks need redacted real samples
  in `test/reconcile_test.dart` before their senders are recommended.
* Not run on a phone: Google sign-in needs the Cloud setup above.

## Gmail scraping: problems found

* **Coverage.** GPay, Paytm and PhonePe do not email every UPI payment; banks vary (some email
  debits, many only SMS), often minutes to hours late. Email cannot be the main signal.
* **Google verification.** Reading mail needs the restricted `gmail.readonly` scope. A public app
  needs Google's OAuth verification plus a yearly third-party security assessment (CASA); an
  unverified app is limited to 100 test users with a warning screen. [cost not verified]
* **Breaks the privacy promise.** Panarivu talks to no server today; Gmail needs sign-in, tokens
  and Google's servers, plus a privacy policy and Play Data safety changes.

## Recommended order of evidence

1. **Notification listener** (Android `NotificationListenerService`): reads the UPI app's own
   "Paid ₹50 to SANTHI MILKS" notification and bank SMS notifications, on the phone, in seconds,
   no Google review. User turns it on in Settings (sideloaded APKs on Android 13+ first need
   "Allow restricted settings"; Play needs a prominent disclosure). Covers GPay, Paytm, PhonePe.
2. **SMS** (GitHub build, opt-in): see `docs/research_sms_and_statement_import.md`.
3. **Gmail** last, optional, a manual "Check Gmail" for leftovers, only if the owner accepts the
   verification work.

## Reconcile screen (proposal)

* Lists pending payments (status pending), newest first.
* Each is matched against evidence: **same amount in paise**, time within −2 to +30 minutes of
  the payment, payee name similarity, UPI reference when present.
* **Auto knock-off** only with amount + time + (payee or UPI ref). Amount + time alone →
  one-tap "Confirm". No evidence → manual Paid / Failed / Cancelled.
* A failure is never decided automatically; Failed or Cancelled removes the pending entry.
* The "Did it go through?" prompt stays as the fallback when no evidence is found.

## 1.13.0: stays connected, sync on open, Paid you back (owner-approved 2026-12-30)

Design: claude.ai artifact "Menu, Paid you back, Gmail fixes".

**Stays connected.** Reading Gmail needs the Gmail grant, not a sign-in. A reopen no
longer calls `attemptLightweightAuthentication()` (on Android it shows Google's account
sheet whenever it can't sign in silently, which looked like a login loop). Instead
`restore(account:)` asks only `authorizationForScopes([gmail.readonly])`, which never
shows UI. The address is saved at connect (`MailList.account`, this phone only, not in
backups) and cleared at disconnect. After a reopen a lost grant shows "not connected"
(Reconnect), never a surprise Google sheet; only Connect may prompt.

**Reconnect.** A silent restore that fails (no network at open) is tried again before
each sync (resume, opening Reconcile). Sync on but Gmail not connected (lost grant, or
connected before 1.13): Home shows "Gmail is not connected" with Reconnect, and ☰ shows a dot.

**When sync runs.** (1) App open, when a payment is pending; (2) back in the app (from the
UPI app), when a payment is pending; (3) opening Reconcile or Sync now. At most once per
2 minutes (`resumeGap`). No background scheduler.

**Paid you back.** A money-in mail (New, or saved as Unknown income) is offered in
To confirm as "<name> paid you ₹X?" when exactly one person who owes you at least X has
a saved name whose every word is a whole word of the bank-written name (any order and
case; a one-letter word may stand for a written-out one: "Suresh M" ~ "SURESH MANI").
Never offered: a bank name with a shop/company/refund/salary word (traders, stores, pvt,
ltd, refund, salary…); and for a one-word saved name ("Ravi"), a bank name of more than
two words. Two offers for one person never add up to more than they owe, and each card's
"After this" counts the cards above it. A paid-back offer also shows on Home ("Paid you
back?") and as the ☰ dot, so it isn't left counted as income.
Yes → a repayment for that person (never income), via the normal Unknown tagging. Not
this → stays in Unknown (this session). Offered items are not listed in Unknown too.

**Menu.** ☰ on Home: Reconcile payments (count = to confirm + paid back + Unknown),
Goals, Bank mail sync, Settings. Settings left Home's top bar for room.
