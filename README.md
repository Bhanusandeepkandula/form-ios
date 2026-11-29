# FORM, built by you.

A native SwiftUI transformation coach: adaptive nutrition, Indian meal planning, training,
recovery and an AI coach. Every number is deterministic, labelled (measured · estimate ·
planned · projection · missing) and safety-gated. Health beats deadlines.

**No Mac needed.** Code is built, tested and screenshotted on GitHub's cloud Macs. You review
screenshots in the browser and install on your iPhone through TestFlight.

## What's in this slice (phase 1)

| Area | Status |
|---|---|
| Design system v3: GO-style blue canvas and white panels, Apple text styles, native Liquid Glass (`DESIGN.md`, `ios/FORM/DesignSystem`) | done |
| Deterministic engine, BMI, Mifflin–St Jeor, TDEE, safe calorie/protein ranges, macros, trends, plateaus, rapid-loss, projections (`ios/Packages/FormCore`) | done, tested |
| Onboarding, 9 screens, value-moment-first, safety gates, plan reveal | done |
| Today, energy & protein ruler gauges, meal log with eaten/skipped, steps capsules | done |
| Journey, weight trend chart (7-day avg, milestone, projection cone), 30-day energy histogram, weigh-in logging | done |
| HealthKit, authorization + steps/weight reads | done (device verification pending) |
| Nutrition / Training / Coach tabs | honest first versions; recipes, AI coach and workout execution are later phases |
| Backend (FastAPI + OpenAI proxy), widgets, Live Activities | phases 3–6, see `docs/ROADMAP.md` |

## Repository

```
DESIGN.md                    design system card (tokens, components, motion, data-viz rules)
ios/project.yml              XcodeGen spec (project is generated in CI, never committed)
ios/FORM/                    SwiftUI app
ios/FORMUITests/             UI tests that capture screenshots + accessibility audit
ios/Packages/FormCore/       pure-Swift engine (builds on Linux and macOS)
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
```

## Claude Code skills

`scripts/install-skills.sh` installs every skill used to build this app into `~/.claude/skills`:
rshankras/claude-code-apple-skills, dpearson2699/swift-ios-skills, komako-workshop/stringers, felipebasurto/unslop-ui,
all 36 repos indexed by twostraws/swift-agent-skills (SwiftUI Pro, SwiftData Pro, Swift Concurrency
and Testing, widgets, App Intents, accessibility, Liquid Glass, App Store Connect CLI…),
theheavenlyd3mon/hermes-profiles `ios-animations`, and the Mobbin plugin (MCP: needs a Mobbin Pro plan).
