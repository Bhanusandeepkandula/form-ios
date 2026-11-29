# FORM privacy policy (draft)

> **Draft for legal review.** Written by the engineering team from what the app and backend
> actually do as of 2026-11-29. It has not been reviewed by a lawyer and must not be published
> until it has. Items marked **[confirm]** need a decision or a fact checked before launch.
> FORM does not claim HIPAA compliance; no assessment or business associate agreement exists.

Last updated: [date of publication]
Controller: [legal entity name, address, contact email] **[confirm]**

## The short version

- Your profile, meals, weigh-ins and Apple Health data are stored on your iPhone.
- Nothing goes to an AI service unless you turn on **AI sharing** in FORM. It is off by default.
- When it is on, your messages to the coach and the food photos you scan are processed by
  OpenAI through FORM's server. Health summaries are shared only if you turn those on too.
- FORM never sells your data, never shows ads and never tracks you across apps or websites.
- You can export everything and delete your account from inside the app at any time.

## 1. What FORM stores on your iPhone

| Data | Where | Notes |
|---|---|---|
| Profile (age, height, weight, activity, sleep times, food preferences, allergies, budget, safety answers such as exercise clearance or kidney status) | App container, JSON file with iOS file protection | Excluded from iCloud backup |
| Meals and weigh-ins you log | On-device database (SwiftData), no iCloud sync | Health data never goes to iCloud (App Review 5.1.3(ii)) |
| Coach conversation cache and suggestion history | App container, complete file protection | Excluded from backup, cleared on sign-out and deletion |
| Sign-in tokens | iOS Keychain, this device only | Never synced or backed up to another device |
| AI sharing choices | App preferences | |

FORM calculates your energy and protein ranges on the iPhone. Those calculations do not need a
network connection or an account.

## 2. Apple Health (HealthKit)

FORM reads only the Health data types you approve on the system permission sheet, for example
weight, steps, sleep and heart rate. iOS does not tell FORM whether you said no, so FORM treats
"no data" and "not allowed" the same way.

- Raw HealthKit records stay on your iPhone.
- FORM writes to Apple Health only what you log in FORM (water, meals' energy and protein,
  workouts, sleep), and only for the types you allow.
- HealthKit data is never used for advertising, marketing, data mining or profiling unrelated to
  your health and fitness, and is never sold or given to data brokers.
- HealthKit data is never stored in iCloud.
- With your explicit permission (section 4), FORM may send **daily summaries** derived from it
  (for example total steps, water, completed exercise minutes or last night's sleep for the day, or a weigh-in)
  to FORM's server so the coach can use them.
  This is shared only to provide FORM's own health and fitness coaching.
- You can change access at any time in Settings, Health, Data access and devices, FORM.

**[confirm]** Apple's HealthKit guidelines allow disclosure to a third party only when it
provides a health or fitness service to the user and only with permission. The legal reviewer
should confirm that passing minimised summaries to OpenAI as a processor for FORM's coaching fits
this rule, or decide to exclude HealthKit-derived values from AI context entirely.

## 3. FORM's server and account

You only need an account for the AI coach and food scanning. You sign in with Apple. FORM asks
Apple for **no name and no email**; it receives a private identifier for your account.

When you are signed in, FORM's server stores:

- your account identifier and sign-in session records;
- your AI sharing choices and when you made them (to prove consent);
- your coach conversations, what the coach remembers about you (you can view, edit and delete
  this), and suggested plan changes with your decisions;
- coach replies can include cards (numbers, charts, meal estimates); they are stored with the
  conversation on FORM's server and deleted with it;
- the profile fields you allow under **Profile**, and daily summaries you allow under
  **Nutrition logs** or **Health summaries**;
- audit records of security-relevant actions (sign-in, consent changes, deletions), which
  contain no health values;
- AI usage records (token counts and cost), used for spending limits. On account deletion these
  are kept without any link to you.

Food photos are sent to the server for an estimate. **[confirm]** retention of uploaded photos
on the server and in OpenAI's systems (the current backend processes the image and returns an
estimate without saving the meal; confirm whether the image file itself is kept).

## 4. AI processing by OpenAI, only with your permission

FORM's coach and food scanning use OpenAI's API as a processor. Before anything is sent, FORM
shows what will be shared and asks you to turn it on. Each part is a separate switch:

| Switch | What is shared | Default |
|---|---|---|
| Coach and food scanning | The messages you type, the food photos you scan, and coach memory | Off |
| Profile | Age, height, weight, activity, food preferences, allergies and safety notes (for example "not yet cleared for exercise") | Off |
| Nutrition logs | Daily calories and protein you log | Off |
| Health summaries | Daily steps and weight | Off |

- Raw HealthKit records, photos of your body and lab results are never sent.
- Your messages and stored data are wrapped as untrusted data before they reach the model, and
  the model cannot change your plan by itself. Every change is a suggestion you accept or reject.
- OpenAI processes this data under FORM's API agreement. **[confirm]** OpenAI's current API
  data-use terms (as of writing, API data is not used to train models by default and may be
  retained for up to 30 days for abuse monitoring unless zero data retention is agreed), the
  data processing addendum, and the processing region.
- Turning a switch off stops sharing straight away. Turning off both summary switches, or AI
  sharing as a whole, deletes the daily summaries stored on FORM's server. Turning off Profile
  clears the profile copy on the server.

## 5. Data minimisation

- The engine runs on the iPhone; the server does not need your data to calculate targets.
- Only daily totals are synced, never individual HealthKit samples.
- Location metadata is removed from photos before upload, and photos are resized.
- Sign in with Apple is used without name or email.
- Sample (demo) data is never sent to the server.
- No analytics or advertising SDKs are included.

## 6. Retention

| Data | Kept |
|---|---|
| On-device data | Until you delete it or delete the app |
| Account, conversations, memory, suggestions | Until you delete them or your account |
| Daily summaries | Until you withdraw the summary switches or delete your account |
| Coach memories with an expiry | Until the expiry date |
| Sign-in refresh tokens | 30 days from last use |
| Idempotency records (to stop duplicate requests) | 24 hours (IDEMPOTENCY_TTL_HOURS) |
| Server backups | [period] **[confirm]** |

## 7. Your choices and rights

- **Export.** Privacy, Export your data. You get a JSON file of everything on the iPhone and,
  if signed in, everything on FORM's server.
- **Delete.** Privacy, Delete account and data. This deletes your FORM account and everything
  linked to it on the server, then everything FORM stores on the iPhone, and signs you out.
  Apple Health data is not touched. To remove FORM from your Apple ID as well, open Settings,
  your name, Sign in with Apple. **[confirm]** server-side revocation of the Apple token is not
  yet implemented (see `docs/SECURITY.md`).
- **Correct.** Edit your profile at any time; edit or delete anything the coach remembers.
- **Withdraw consent.** Turn off any AI sharing switch at any time.
- Depending on where you live (for example the EU/UK under GDPR, or US states such as California,
  Virginia and Washington's My Health My Data Act), you may have further rights.
  **[confirm]** jurisdiction-specific sections, the legal bases (consent for health data), the
  consumer health data privacy notice required in Washington and Nevada, and how to contact us.

## 8. Children

FORM is not for people under 18. The calorie engine refuses to set targets under that age.
**[confirm]** age gate and age rating wording.

## 9. Security

Data in transit uses TLS 1.2 or newer. Tokens are stored in the iOS Keychain. Files use iOS data
protection. The OpenAI key exists only on FORM's server. See `docs/SECURITY.md` for detail.

## 10. Medical disclaimer

FORM is a lifestyle and fitness tool. It does not diagnose, treat or prevent any condition and is
not a substitute for professional medical advice. Estimates are estimates. If you have chest
pain, fainting or severe breathlessness, stop and get urgent care.

## 11. Changes

We will show a notice in the app and ask for AI sharing permission again if what we share or who
we share it with changes (the consent version in the app is bumped).

## 12. Contact

[privacy contact email and postal address] **[confirm]**
