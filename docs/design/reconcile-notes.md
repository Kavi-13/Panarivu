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

**Gmail query.** `{from:<known senders> debited credited} after:<epoch> before:<epoch>`
(epoch seconds keep the window exact; plain dates mean midnight Pacific). Built-in senders:
`alerts@hdfcbank.bank.in`, `alerts@hdfcbank.net`, `alerts@axis.bank.in`, `alerts@axisbank.com`
(only these were verifiable). Other banks are **learned**: a sender is saved when a mail from
it is used. A mail from an unknown sender counts only with a UPI ref or UPI ID (keeps shop
and order mails out).

**Matching** (`lib/models/reconcile/reconciler.dart`):
* same amount in paise; mail received −2 to +30 min from pay time (pay time = the entry's app
  ref `BT<µs>`, `Entry.paidAt`); day-only entries match on the day but auto-confirm only by ref;
* auto knock-off: amount + time + (UPI ref, or UPI ID from the scanned QR matched against the
  mail's possibly masked ID — `*********rge2@okpayaxis` ↔ `euronetrecharge2@okpayaxis`: same
  handle, visible tail ≥3 chars — or payee name similarity);
* amount + time only → one-tap confirm; failed mail → suggestion only;
* same-amount payments to the same payee form a group: paired in time order only when the
  group has as many mails as payments; otherwise nothing is guessed.

**No duplicate knock-off.** Every used mail id is stored (`used_mails`) and never used again.
Owner's example: two ₹50 payments; mail 1 confirmed payment 1, so it can never confirm
payment 2 in any later check.

**Unknown tab.** Successful debit/credit mails of the last 7 days that no saved entry explains
(same direction + amount on the same day or the day before, or same ref; one entry explains
one mail; a split payment counts as one debit; a bulk batch as one transaction). Debit →
expense category; credit → income source **or** repayment from a person (new person allowed);
or Ignore. Rebuilt from Gmail on every check; nothing about it is stored.

**Storage (schema v7).** Only `used_mails(message_id, mail_at)` — the mail's own received
date — and `mail_senders(address)`. No mail text, ever. **3-month rule**
(`MailRetention`): keep ids of the current month + 3 previous months; when a month drops out its
ids are deleted and the scan floor (`settings: reconcile.floor`) moves to the start of the
oldest kept month; Gmail is never searched before the floor. A backup restore clears
`used_mails` and sets the floor to now; the floor is device state and is not exported.

**Parser** (`lib/models/reconcile/payment_email.dart`) handles HDFC's current debit layout
(owner's real mail: masked VPA, payee in brackets, 8-digit ref `00296114` with leading zeros),
the legacy layout, the HTML credit layout ("Sender: NAME (VPA: …)"), refs of 6–22 digits,
skips ₹1–2 verification credits, OTPs, offers.

### Setup the owner must do (not possible from code)

1. Google Cloud project → enable **Gmail API**.
2. OAuth consent screen: External, add scope `gmail.readonly`, add test users (≤100 while unverified).
3. Credentials: **Android** client (package `com.kavi.budget_tracker`, release SHA-1 of the `7786bf0e…`
   cert, plus the debug SHA-1 for dev) and a **Web** client.
4. Build with `--dart-define=GMAIL_WEB_CLIENT_ID=<web client id>`. Without it the screen shows
   "not set up in this build" and works manually.
5. Before a public release: Google verification of the restricted scope + yearly CASA assessment,
   privacy policy, Play Data safety form (email read on device, not shared). [cost not verified]

### Research (2026-12-20, sources in the session report)

* Only HDFC and Axis alert senders are publicly verifiable; RBI's `.bank.in` move changed
  sender domains in different shapes, so senders are learned, not guessed.
* From Jan 2027 HDFC, ICICI, Canara stop SMS for small UPI amounts; email becomes the record.
* No public failed-UPI email template was found; refunds arrive as normal credits.

### Not verified yet

* Only one real mail (HDFC debit). Collect redacted real samples (SBI, ICICI, Axis, Canara,
  Indian Bank, HDFC credit) and add them to `test/reconcile_test.dart`.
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
