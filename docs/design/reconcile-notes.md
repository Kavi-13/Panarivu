# Payment confirmation and a Reconcile screen: notes (2026-12-19)

**Owner decision (2026-12-20): Gmail OAuth, reversing 2026-12-19's "no email".** Built on
branch `feature/month-money` (not released): Reconcile screen + Gmail (`gmail.readonly`) as the
evidence source. Problems below still stand and were accepted knowingly. The notification
listener remains the better primary signal and can feed the same `Reconciler` later.

~~Owner decision (2026-12-19): no email.~~ (superseded)

## What was built (2026-12-20)

| Layer | File | What |
|---|---|---|
| Model | `lib/models/reconcile/payment_email.dart` | `PaymentEmailParser`: bank/UPI debit alerts → `PaymentEvidence` (paise, payee, VPA, 12-digit ref, success/failed). Skips credits, OTPs, offers. |
| Model | `lib/models/reconcile/reconciler.dart` | `Reconciler`: rules in "Reconcile screen" below; one mail serves one payment; two same-amount same-payee payments are never guessed. |
| Data | `lib/data/gmail_source.dart` | `GmailSource`: google_sign_in 7 + Gmail REST, read-only, on the phone; nothing stored. |
| Controller | `lib/controllers/reconcile_controller.dart` | Scan window: oldest pending −2 min (max 30 days) → now. Auto knock-offs call `markPaid` with the bank ref. |
| View | `lib/views/reconcile_view.dart` | Connect / Check now / Disconnect; per payment "It was paid" / "It failed". Home pending card → "Reconcile". |

Payment time comes from the pending entry's ref `BT<µs>` (entries store only a day).
`INTERNET` permission added to the release manifest (Gmail only).

### Setup the owner must do (not possible from code)

1. Google Cloud project → enable **Gmail API**.
2. OAuth consent screen: External, add scope `gmail.readonly`, add test users (≤100 while unverified).
3. Credentials: **Android** client (package `com.kavi.budget_tracker`, release SHA-1 of the `7786bf0e…`
   cert, plus the debug SHA-1 for dev) and a **Web** client.
4. Build with `--dart-define=GMAIL_WEB_CLIENT_ID=<web client id>`. Without it the screen shows
   "not set up in this build" and works manually.
5. Before a public release: Google verification of the restricted scope + yearly CASA assessment,
   privacy policy, Play Data safety form (email read on device, not shared). [cost not verified]

### Not verified yet

* Parser wording is tested on synthetic alerts modelled on HDFC-style text, not real mails from
  each bank. Collect redacted real samples (HDFC, SBI, ICICI, Axis, Indian Bank, GPay/PhonePe/Paytm)
  and add them to `test/reconcile_test.dart`.
* Not run on a phone: Google sign-in needs the Cloud setup above.

Owner's idea: instead of asking "Did the payment go through?", read each payment's email (Gmail)
by time and rupees; a separate Reconcile screen shows paid / failed / cancelled; a confirmed
match is knocked off automatically, the rest reconciled by hand.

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
