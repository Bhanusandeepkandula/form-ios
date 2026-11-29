# FORM, built by you.

A native SwiftUI transformation coach: adaptive nutrition, Indian meal planning, training,
recovery and an AI coach. Every number is deterministic, labelled (measured · estimate ·
planned · projection · missing) and safety-gated. Health beats deadlines.

**No Mac needed.** Code is built, tested and screenshotted on GitHub's cloud Macs. You review
screenshots in the browser and install on your iPhone through TestFlight.

## What's built

| Phase | Area | Status |
|---|---|---|
| v4 | GO-style revamp: six themes with matching app icons, Space Grotesk, 3 tabs (Today, Coach, You), Today pager of five trackers (Steps, Water, Food, Exercise, Sleep), new onboarding, illustrations, pull-up fun facts | integrated on `revamp/v4`; every Swift file parses; **not yet compiled** |
| v4 | AI coach v2: structured replies rendered as native cards (metric, chart, meal, plan, choices, action, warning), photo scan in chat, Standard and Lite models | engine and backend tests pass; iOS UI written |
| v4 | Widgets and Live Activities per tracker (steps, water, food, exercise, sleep), walk and bedtime activities, Control Center controls | written |
| 1 | Deterministic engine (energy, nutrition, recipes, training, recovery, hydration, steps, sleep, widgets snapshot) | **403 FormCore tests in 51 suites pass** (Swift 6.2.1, Linux) |
| 3 | FastAPI backend: Apple sign-in, OpenAI Responses proxy, coach tools and cards, proposals, memory, spending caps | **92 tests pass**, OpenAPI contract current, runs in Docker |
| 4 | Recipes, weekly plan, groceries vs budget, pantry, meal prep, restaurant estimates, photo scan with review (now under Today, Food) | engine tests pass; UI written |
| 5 | Exercise library, program generator, progression, live workout, history, recovery and readiness (now under Today, Exercise and Sleep) | engine tests pass; UI written |
| 6 | Reminders, Siri shortcuts, progress photos, health journal, weekly review (now under You) | engine tests pass; UI written |
| 7 | Consent, export, account deletion, privacy manifest, security and test docs | written |
| 8 | TestFlight workflow, App Store checklist | written; needs Apple account |

"Written" means the SwiftUI screens have not been compiled yet: there is no Mac or Swift toolchain in the authoring environment. The first compile runs on GitHub's macOS runner (`.github/workflows/ios.yml`).

## Repository

```
DESIGN.md                    design system card (tokens, components, motion, data-viz rules)
ios/project.yml              XcodeGen spec (project is generated in CI, never committed)
ios/FORM/                    SwiftUI app
ios/FORMUITests/             UI tests that capture screenshots + accessibility audit
ios/Packages/FormCore/       pure-Swift engine (builds on Linux and macOS)
ios/FORMWidgets/             widget extension and Live Activities
backend/                     FastAPI service, Alembic migrations, tests
contracts/                   OpenAPI contract and USDA food seed
prompts/                     versioned coach, scan and image prompts
infra/                       Dockerfile and docker compose
scripts/engine_reference.py  independent Python reference that generates golden fixtures
.github/workflows/ios.yml    build + tests + screenshots on every push
.github/workflows/testflight.yml  manual: ship a build to your iPhone
docs/                        decisions, install guide, limitations, roadmap
```

## See it running (from Windows)

1. Push to `main` (or Actions › *iOS build, tests & screenshots* › Run workflow).
2. Open the run › **Artifacts** › download `screenshots`.
3. To install on your phone, follow `docs/INSTALL_ON_IPHONE.md` (needs the $99/yr Apple Developer Program).

## Local checks you can run anywhere

```bash
python3 scripts/engine_reference.py --check
python3 scripts/check_asset_names.py        # every asset name used in Swift exists in the catalog
(cd ios/Packages/FormCore && swift test)
(cd backend && python -m pytest -q && python scripts/export_openapi.py --check)
```

## Claude Code skills

`scripts/install-skills.sh` installs every skill used to build this app into `~/.claude/skills`:
rshankras/claude-code-apple-skills, dpearson2699/swift-ios-skills, komako-workshop/stringers, felipebasurto/unslop-ui,
all 36 repos indexed by twostraws/swift-agent-skills (SwiftUI Pro, SwiftData Pro, Swift Concurrency
and Testing, widgets, App Intents, accessibility, Liquid Glass, App Store Connect CLI…),
theheavenlyd3mon/hermes-profiles `ios-animations`, and the Mobbin plugin (MCP: needs a Mobbin Pro plan).
