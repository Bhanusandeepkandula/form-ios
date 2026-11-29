# App Store submission checklist

For FORM 0.1 (bundle `app.form.coach`, iPhone only). Each item names the guideline, what FORM
does, where it lives, and its state: **done**, **lead** (needs integration by the lead),
**backend**, or **owner** (a decision or account task for the owner). Re-read the live
guidelines before submitting; they change.

## 1. Guideline map

### 1.4.1 Safety, physical harm (health and medical)
| Requirement | FORM | State |
|---|---|---|
| Health calculations must be accurate and the method disclosed | Mifflin–St Jeor, activity factors, WHO and Asian BMI cut-offs, NICE waist-to-height; every number labelled Measured, Estimate, Planned, Projection or Missing; method shown in Profile, "How your plan is calculated"; Swift and Python implementations agree on golden fixtures in CI | done |
| No diagnosis; remind people to see a doctor | Coach system prompt forbids diagnosis; safety gates (pregnancy, eating-disorder history, underweight, kidney disease, under 18) block deficits and send people to a clinician; urgent-care line shown on-device for emergency wording, even offline | done |
| No dangerous advice | Calorie floors (1500/1200), never faster than 1 % body weight a week, no compensatory exercise, missed sessions never doubled; the coach can only propose, the person accepts | done |
| Photo estimates must not look precise | Scan review shows ranges rounded to 10 kcal, "Estimate" tags, confidence, assumptions, oil and sauce questions; never saved without review | done |
| Medical disclaimer visible | Onboarding and Coach copy (see section 4); also in the App Store description | lead, owner |

### 2.5.1 Software requirements (public APIs, HealthKit for its intended purpose)
| Requirement | FORM | State |
|---|---|---|
| Public APIs only | HealthKit, AuthenticationServices, PhotosUI, UIImagePickerController, ImageIO, Network, Security, CryptoKit | done |
| HealthKit used for health and fitness only, clearly identified in the UI | Onboarding "Connect Apple Health" step; Profile, Apple Health section; description must mention Apple Health | done, owner (description) |
| Purpose strings for every protected resource | `NSHealthShareUsageDescription`, `NSHealthUpdateUsageDescription` (exist); `NSCameraUsageDescription`, `NSPhotoLibraryUsageDescription` (add, see the integration notes) | lead |
| Privacy manifest | `ios/FORM/Support/PrivacyInfo.xcprivacy`: no tracking, UserDefaults CA92.1, collected types listed below | done; lead must ensure it is in Copy Bundle Resources |

### 4.8 Login services
| Requirement | FORM | State |
|---|---|---|
| If a third-party or social login is used, offer an equivalent privacy-focused login | The only login is Sign in with Apple, with no name or email requested | done |
| Don't require login for features that don't need an account | Onboarding, Today, Nutrition, Training and Journey work signed out; only the coach and photo estimates need an account | done |
| Sign in with Apple entitlement | `com.apple.developer.applesignin = [Default]` | lead |

### 5.1.1 Data collection and storage
| Requirement | FORM | State |
|---|---|---|
| (i) Privacy policy link in App Store Connect and inside the app | Draft `docs/PRIVACY.md` (needs legal review and hosting); in-app link shown when `FORMPrivacyPolicyURL` is set in Info.plist | owner, lead |
| (ii) Consent for data collection; let people withdraw it | AI sharing off by default, four switches, each with one plain line, revocable at any time in Privacy | done |
| (iii) Data minimisation | Daily totals only, no raw HealthKit samples, no name or email, EXIF stripped, demo data never synced | done |
| (iv) Respect permission denial | HealthKit denial treated as no data; camera unavailable or denied falls back to the library; everything works without AI | done |
| (v) Account deletion inside the app | Privacy, Delete account and data: confirmation, `DELETE /v1/account?confirm=true`, then all local data and Keychain cleared | done |
| (v) Revoke Sign in with Apple tokens on deletion | Server must call Apple's `/auth/revoke` (TN3194); not implemented yet | **backend** (blocker to fix before review) |
| (vi) No surreptitious data discovery | None | done |

### 5.1.2(i) Data use and sharing, third-party AI
| Requirement | FORM | State |
|---|---|---|
| Clearly disclose where personal data is shared with third parties, including third-party AI, and get explicit permission first | Consent screen before the first coach message or scan names OpenAI, lists what is always sent and what is optional, nothing pre-selected; server refuses AI calls without `ai_processing` consent | done |
| Don't use data for anything not disclosed | No ads, analytics or tracking SDKs; `NSPrivacyTracking = false` | done |

### 5.1.3 Health and health research
| Requirement | FORM | State |
|---|---|---|
| (i) No health data for advertising, marketing or data mining; no sale | Stated in PRIVACY.md; no ad or analytics SDKs | done |
| (i) Disclosure to third parties only for health and fitness services with permission | OpenAI is used only as a processor for FORM's coaching, with explicit consent and minimised summaries | owner to confirm with legal (PRIVACY.md section 2) |
| (ii) No false or inaccurate data written to HealthKit | FORM requests no write types today | done |
| (ii) No personal health information in iCloud | SwiftData without CloudKit, files excluded from backup, Keychain device-only | done |

## 2. App Store Connect privacy label

Answers must match `PrivacyInfo.xcprivacy`. All are **linked to the user**, **not used for tracking**, purpose **App functionality**.

| Data type | Collected because |
|---|---|
| Health | Profile and nutrition summaries with consent |
| Fitness | Step summaries with consent |
| User ID | FORM account from Sign in with Apple |
| Photos or videos | Food photos sent for estimates |
| Other user content | Coach messages and memory |

Not collected: name, email, location, contacts, browsing, purchases, diagnostics, advertising data.

## 3. Review notes to paste into App Store Connect

- Try everything without an account: on the welcome screen tap "Explore with sample data". Sample
  data is labelled and never leaves the device.
- The coach needs Sign in with Apple (any Apple ID works) and the AI sharing permission, which
  the app asks for in plain language before anything is sent to OpenAI.
- Account deletion: Coach, the hand icon (Privacy), Delete account and data.
- Health data stays on the device; only daily summaries are shared, and only if turned on.
- [Backend URL is live and reachable from Apple's network.] **owner**

## 4. Copy

**Medical disclaimer** (App Store description, onboarding, Profile):
> FORM is a lifestyle and fitness app, not a medical device. It doesn't diagnose or treat any
> condition. Numbers are estimates. Check with your clinician before changing your diet or
> starting exercise. If you have chest pain, fainting or severe breathlessness, stop and get
> urgent care.

**AI disclosure** (description):
> The optional coach is powered by OpenAI. It's off until you turn it on, and you choose what it
> can see.

**Apple Health mention** (description, required by 2.5.1):
> Works with Apple Health to read the measurements you choose, such as weight, steps and sleep.

## 5. Age rating

Answer the questionnaire honestly: medical or treatment information (yes, frequent), health and
wellness topics (yes), user-generated content (AI chat, no sharing between users), no web
browsing, no gambling, no mature content. FORM is designed for adults and the engine refuses to
set targets under 18, so choose the higher rating if offered a choice and say "for adults" in the
description. **owner** to confirm the final rating in App Store Connect.

## 6. Screenshots plan

iPhone only (`TARGETED_DEVICE_FAMILY = 1`). Required size: 6.9-inch display (1320 × 2868 or
1290 × 2796); smaller sizes scale down. Captured by `ScreenshotTests` in CI with sample data,
light and dark. Captions in sentence case, no em dashes.

| # | Screen | Source | Caption |
|---|---|---|---|
| 1 | Today, energy and protein gauges | `light-1-today` | Your day, in real numbers |
| 2 | Plan reveal | `08-plan-reveal` | A plan built from your body, not a template |
| 3 | Journey, weight trend | `light-3-journey` | Trends, not daily noise |
| 4 | Nutrition | `light-4-nutrition` | Indian meals that fit your budget |
| 5 | Training week | `light-5-training` | Starts gentle, builds safely |
| 6 | Coach chat with a proposal card | new capture with a signed-in test account | Suggestions you approve |
| 7 | Scan review | new capture (needs a backend scan fixture) | Photo estimates you check first |
| 8 | Privacy summary | `CoachFlowTests` screenshot | You choose what's shared |

Shots 6 and 7 need a staging backend and are **lead** work; until then submit 1–5 and 8.

## 7. Before you press submit

- [ ] Backend deployed over HTTPS, `FORMAPIBaseURL` set for Release
- [ ] Apple token revocation on deletion (backend), then `BackendCapabilities.appleTokenRevocation = true`
- [ ] Privacy policy reviewed by a lawyer and hosted; URL in App Store Connect and `FORMPrivacyPolicyURL`
- [ ] Sign in with Apple capability on the App ID and in the entitlements
- [ ] Camera and photo library purpose strings in Info.plist
- [ ] `PrivacyInfo.xcprivacy` present at the root of the built `.app`
- [ ] Xcode privacy report generated (Product, Archive, Generate Privacy Report) and matches section 2
- [ ] Privacy label answers entered as in section 2
- [ ] OpenAI data processing terms and retention checked and reflected in PRIVACY.md
- [ ] Demo, debug login and API override absent from the Release build (all `#if DEBUG`)
- [ ] Tested on a physical iPhone: HealthKit read, camera scan, sign in, deletion
- [ ] UI tests and engine tests green in CI on the release commit
