# "Introducing Panarivu" film: content plan (draft for approval)

Built with coreyhaines31/marketingskills: `product-marketing` (positioning), `copywriting` (lines),
`video` + `references/code-rendered-product-films.md` (real screens, claims checked in code,
no long crossfades, no recap, end card with one line).

Format: 9:16 vertical, about 55 s, English on-screen captions, original music, no voice.
For WhatsApp status, Instagram Reels and YouTube Shorts.

## 1. Positioning (product-marketing)

| | |
|---|---|
| One line | Panarivu (பணறிவு, "money sense") is a private money app for India that logs your spends for you and coaches your money habits. |
| Who it's for | Salaried Indians, 22–40, who pay by UPI all day and lose track by the 20th. |
| Pain | UPI made paying painless, so money leaves without being noticed. Manual expense apps get abandoned in a week. Bank apps show transactions, not habits. |
| Why Panarivu | 1. Bank mails become entries by themselves. 2. Pay from Panarivu with any UPI app, so you keep each app's cashback. 3. Habits checked against ideas from well-known money thinkers. 4. Data stays on the phone: no account, no server. |
| Competitors | Walnut / Axio / ET Money (read SMS, upload data, push products), spreadsheets, bank apps. |
| Objection: "Is my data safe?" | Answered on screen: on-phone only, Gmail read-only, PIN/fingerprint, your own backup file. |

## 2. Opening line: pick one (copywriting)

- **A (recommended).** "UPI made paying easy. Tracking it? Not so much."
- **B.** "Salary on the 1st. Gone by the 20th. Where did it go?" (the current opener)
- **C.** "Your money talks. Panarivu listens."

## 3. Storyboard

| # | Time | Caption (on screen) | Screen (real app) | Motion |
|---|---|---|---|---|
| 1 | 0–3 s | Opening line (A/B/C) | Dark card, line types in | Words land one by one |
| 2 | 3–6 s | **Introducing Panarivu** · பணறிவு · *money sense* | Logo | Logo scales in, Tamil word fades in under it |
| 3 | 6–13 s | **Your bank mails log your spends.** / Matched payments, ready to confirm. Unknown ones wait for a tag. | Bank mail sync → To confirm / Unknown tabs | Mail card flies into the phone, then a tap on Confirm |
| 4 | 13–20 s | **Pay with any UPI app. Keep your offers.** / Pick Paytm, GPay or PhonePe, whichever has today's cashback. Logged the moment you pay. | Pay → UPI app picker → Paid | Taps on amount, app, then the "Paid" screen |
| 5 | 20–24 s | **Split it on the spot.** / Remind on WhatsApp later. | Split + remind | Two quick taps |
| 6 | 24–31 s | **Know what's safe to spend today.** / And what moved versus your usual month. | Home → This month (What moved) | Scroll |
| 7 | 31–39 s | **Your habits, checked by money thinkers.** / 14 checks inspired by Housel, Buffett & Munger, Bogle, Taleb and Naval. | Mindset score | Score counts up to the screen's value; names appear as chips |
| 8 | 39–44 s | **Goals in rupees or grams of gold.** | Goals list (8 g gold + ₹60,000) | Progress bars fill |
| 9 | 44–51 s | **Private by design.** / No account. No server. Data stays on your phone. / Gmail read-only. PIN or fingerprint. Backup to your own file. | Lock screen → Backup settings | Lock dots fill, shield icon checks |
| 10 | 51–55 s | Panarivu · *Money sense, made for India.* · Android · ask for your copy | End card, TechInsight AI | Calm, centered |

Phone frame: real 20:9 phone (412 × 915 dp screen), status bar with camera hole, gesture bar.
The old frame was tablet-shaped (see `working/phone_fix.png`).

## 4. Claims checked in code (video skill: "check claims in code")

| Claim | Where it's true |
|---|---|
| Logs from bank mails | `lib/data/gmail_source.dart` (scope `gmail.readonly`), `reconcile_view.dart`: To confirm / Unknown, unknown saved after 1 hour |
| Mail never stored or sent | `gmail_source.dart` doc: parsed in memory; only mail id + time kept (3-month rule) |
| Any UPI app, logged on pay | `upi_launcher.dart`, `pay_view.dart` |
| Offers | Offers come from the UPI apps. Panarivu doesn't show or apply them, so the caption says "keep your offers", never "get offers" |
| 14 checks, thinkers | `docs/money_mindset_algorithms.md` A1–A14. Caption says "inspired by", never "approved by" (no endorsement) |
| No account / no server | No backend in the app; backup is a local file |

## 5. Risks to know before posting

1. **Gmail for friends:** while the Google OAuth app is in Testing, only listed test users can connect Gmail. Showing the feature in a public reel invites people who can't use it yet. Fine for friends you add; for public posts, wait for Google verification.
2. **Thinker names:** using names for "inspired by" is common and already in the Play listing draft. Don't use their photos.
3. **Not advice:** keep "Not investment advice" small on the Mindset scene (finance apps get scrutiny).

## 6. New screens to render (from the app's screenshot harness)

Bank mail settings, To confirm tab, Unknown tab, Mindset score (light), UPI app picker, backup settings. All with the fictional sample data (Ravi Kumar, Suresh M, Saravana Bhavan).
