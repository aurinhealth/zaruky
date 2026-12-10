# Review rules for Warranty Guard (Hlídač záruk)

iOS 26+ app in SwiftUI, SwiftData + CloudKit, Vision OCR, Apple Foundation Models, StoreKit 2, WidgetKit.
The user scans a receipt, the app reads it on the phone, saves the purchase and reminds them
30 days before the warranty ends. First 5 receipts free, then a one-time unlock (`cz.zaruky.app.lifetime`).

## What to look for

Report only problems a user would **see** or that would **save wrong data**. For each one:

1. Severity: Critical (data loss, crash, paid feature lost, wrong reminder), High (wrong value
   saved or shown, broken flow), Medium (edge case with a workaround).
2. A scenario step by step: what the user does, what they expect, what happens.
3. The line that causes it.

Do **not** comment on style, naming, formatting, refactors, comments or "consider" ideas.
If you are not sure it is a real bug, say so in one line instead of guessing.

## Rules that matter in this app

- **User data never leaves the phone.** The App Store label is *Data Not Collected*. No analytics,
  no network calls with receipt text, photos or purchases. iCloud (CloudKit private database) is the only sync.
- **SwiftData + CloudKit schema**: every new property needs a default value or must be optional; no
  `@Attribute(.unique)`; renaming or removing a property loses the user's data. Flag any of these.
- **Warranty dates**: `warrantyEndDate` = purchase date + warranty months, in the user's calendar.
  Check month ends (31.1. + 1 month), leap years, time zones and the US month-first date order.
- **Reminders**: local notifications 30 days before the end; iOS keeps at most 64 pending ones.
  Editing, deleting or restoring a purchase must reschedule or remove its notification.
- **Paywall**: 5 receipts free. Purchases restored, Family Sharing on. A free user must never lose
  access to receipts they already saved; a paid user must never be blocked.
- **10 languages** (cs, en, de, sk, pl, fr, es, it, pt, nl). Czech, English and German are written in the
  code as `L("česky", "English", "Deutsch")`; the rest live in `Zaruky/Models/Translations/`, keyed by the
  English text. A new or changed English string without entries there shows English in 7 languages: flag it.
  Plurals go through `AppFormat.word`.
- **Receipt parsing** (`ReceiptParser`): the rule-based fallback runs on every phone; the on-device model
  only on newer ones. A change must keep both paths giving the same field for the same receipt.
- **Widgets** read a snapshot from the app group (`WidgetSnapshot`); a change to saved purchases must refresh it.
- No mention of any other company or product brand in the app, the store texts or the website.
