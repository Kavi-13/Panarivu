# Payment confirmation and a Reconcile screen: notes (2026-12-19)

**Owner decision (2026-12-19): no email.** Gmail is out. Build the notification listener as the
evidence source, with the Reconcile screen below. SMS stays a later, optional source.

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
