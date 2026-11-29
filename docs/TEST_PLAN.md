# Test plan

Maps brief section 18 to tests that exist today, and is honest about the gaps. "Covered" means
an automated test asserts the behaviour; "Partial" means some of it; "Planned" means nothing
automated yet; "Manual" means it can only be checked on a device.

Where tests live:

| Suite | Path | Runs |
|---|---|---|
| FormCore engine (Swift Testing) | `ios/Packages/FormCore/Tests/FormCoreTests/` (Engine, Nutrition, Platform, Recovery, Training) | CI, Linux and macOS |
| Python reference fixtures | `scripts/engine_reference.py --check` | CI, Linux |
| Backend (pytest) | `backend/tests/` | backend CI |
| UI tests, screenshots and accessibility audit | `ios/FORMUITests/ScreenshotTests.swift` | CI, simulator |
| UI tests, coach, consent and deletion without a backend | `ios/FORMUITests/CoachFlowTests.swift` | CI, simulator |

No test in this list has been run by the agent that wrote this file (no Swift toolchain here).
CI results are the source of truth.

## 1. Unit tests (brief: calculations and rules)

| Brief item | Tests | Status |
|---|---|---|
| BMI, BMR, macros | `bmiUsesExactHeight`, `mifflinFixture`, `macrosAreEnergyConsistent`, `matchesIndependentReference`, `ownerFixtureMatchesBrief`; backend `test_targets_match_fixture`, `test_engine_matches_golden_fixture` | Covered |
| Raw and cooked yield | `rawToCookedYields`; backend `test_raw_vs_cooked_with_yield` | Covered |
| Budget | `fixtureWeekFitsTheBudget`, `roundsUpToPackagesAndSubtractsPantry`, `separatesConsumedCheckoutAndStock`, `editedPriceChangesTheTotal` | Covered |
| Trends | `steadyLossIsDetected`, `oneDayNeverDrivesTrend`, `sameDayWeighInsCollapse`, `projectionOnlyWhenMovingTowardTarget`; backend `test_weight_trend_rules` | Covered |
| Safe limits | `neverBelowFloorOrFasterThanOnePercent`, `safetyGatesWithholdDeficit`, `underweightGetsNoDeficit`, `clinicianOverrideWins` | Covered |
| Missing data | `missingInputsAreNotZero`, `missingDataBlocksWithReasons`, `unloggedDaysAreUnknownNotZero`, `noNightsIsEmptyNotZero`, `missingLoadIsNilNotZero`; backend `test_missing_nutrients_stay_missing` | Covered |
| Time zones | `dailyReminderKeepsWallClockAcrossSpringForward`, `repeatedTimeFiresOnceWhenClocksFallBack`, `sameRuleResolvesInEachTimeZone`, `lateEveningAndEarlyMorningBelongToTheSameNight` | Covered |
| Event idempotency | `actionQueueAppliesEachActionOnce`; backend `test_idempotent_coach_message_replays_without_ai`, `test_idempotent_recipe_create`, `test_scan_idempotency_avoids_second_charge` | Covered server side. Client `OfflineQueue` dedupe and replay order: Planned (C3) |

## 2. Integration and UI scenarios

| Scenario | Tests | Status |
|---|---|---|
| Skipped meal | `skippedAndPlannedMealsAreNotEaten`, `skipAdvancesToNextMealWithoutAddingEnergy` | Covered (engine). UI: Planned |
| Partial or replaced meal | `DayLedger` counts them as eaten; `swapChangesOnlyThatDay` | Partial: no test for partial quantities |
| Restaurant meal (biryani) | none | Planned: range, oil question and no punishment |
| Uncertain scan | backend `test_valid_scan_returns_ranges_and_asks_about_oil`, `test_food_key_outside_allowed_list_is_invalid`, `test_upstream_failure_and_bad_image`, `test_scan_needs_consent` | Server covered. Client review (ranges, rounding, oil adds kcal, unknown energy not counted, never auto-saves): Planned (C5, U4) |
| Allergy | `allergensAreMarked`, `peanutAllergyAdaptsByStandardSwaps`, `respectsAllergiesAndDiet`; backend `test_allergy_conflict_blocks_proposal` | Covered |
| Diet switch | `dietFilteringOfTheLibrary`, `dietMatchesProfileRawValues` | Covered |
| Budget exceeded | `overBudgetSuggestsSwapsThatKeepProtein`, `impossibleBudgetIsReportedNotHidden` | Covered |
| Sleep change | `fourHoursOfSleepIsLowWithALighterSessionAndNoFoodChange`, `fourHoursSleepProposesALighterSessionAndKeepsFood` | Covered |
| HealthKit denial | Denial looks like no data by design; `noDataIsNeutral` | Partial. Device: Manual (M1) |
| HealthKit revocation, deletion | none | Manual (M2) |
| HealthKit overlap | `stagesAreSummedPerSourceAndOverlapIsNotDoubleCounted`, `overlappingWorkoutsAreDeduplicatedPreferringFORM` | Covered |
| Extra workout | `extraWorkoutIsCountedNotEatenBack` | Covered |
| Missed workout | `missedWorkoutReschedulesWithoutDoubling`, `fewerDaysDropsSessionsWithoutDoubling`; backend `test_missed_workout_is_never_doubled` | Covered |
| Pain | `painDeloadsAndStopsProgression`, `personalBestsNeedHistoryAndIgnorePainSets` | Covered |
| Rapid loss | `rapidLossFlagged`, `rapidLossSuggestsMoreFoodNeverLess` | Covered |
| Plateau | `plateauFlagged`, `plateauHoldsSteadyAndMissedSessionsMove` | Covered |
| Deadline change | `slowProgressMovesTheDateNotTheFood` | Covered |
| Invalid AI JSON | backend `test_invalid_json_retried_once_then_succeeds`, `test_invalid_twice_is_typed_error`, `test_ai_failure_mid_stream_degrades` | Server covered. Client lenient decoding of proposals, SSE and scans: Planned (C1, C2) |
| Rate limit | backend `test_ai_rate_limit`, `test_user_cap_blocks_before_any_ai_call`, `test_global_cap_blocks_everyone` | Server covered. Client `Retry-After` and no retry on budget: Planned (C4) |
| Offline | `CoachFlowTests.test01` (no backend shows sign-in or the deterministic fallback, never the chat) | Partial. Airplane-mode chat fallback, queued rejection: Planned (U2) |
| Failed image generation | backend `test_image_failure_leaves_failed_job` | Server covered |
| Timezone reminder | Platform DST and time-zone tests above | Covered |
| Memory deletion | backend `test_memory_crud_and_disable` | Server covered. Client screen: Planned (U3) |
| Account deletion | backend `test_export_and_delete_cascade`; `CoachFlowTests.test03` (confirmation appears, cancel deletes nothing) | Partial: the client path after confirming (server call, Keychain and local wipe) is not automated |
| Unauthorized access | backend `test_cross_user_access_is_404`, `test_expired_access_token`, `test_refresh_rotates_and_reuse_revokes_family` | Server covered. Client single-flight refresh: Planned (C4) |
| Consent | `CoachFlowTests.test02` (off by default, a category doesn't turn on sharing, survives relaunch); backend `test_requires_ai_consent`, `test_health_sync_requires_consent`, `test_health_tools_gated_by_ai_health_sharing`, `test_withdrawing_health_sync_deletes_summaries` | Covered |
| Privacy summary | `CoachFlowTests.test04` | Covered |
| Prompt injection | backend `test_injection.py` (7 tests) | Server covered. Client link stripping: Planned (C6) |
| Accessibility | `ScreenshotTests.test04_AccessibilityAudit` (Today, Journey) | Partial: Coach, Privacy and Scan not audited yet (U5) |

## 3. Planned client tests

The app has no unit-test target, so client logic tests need either a `FORMTests` target in
`project.yml` or moving the pure pieces into FormCore. Candidates, in priority order:

| ID | What | Notes |
|---|---|---|
| C1 | `SSEParser` and `SSELineSplitter`: CRLF, CR, multi-line `data:`, comments, missing final blank line, `id`, `retry` | Pure, move to FormCore |
| C2 | `CoachStreamEvent.decode` for each server event (`conversation`, `text.delta`, `tool.*`, `proposal.created`, `message.completed`, `error`) and the short names; `Proposal` with `path/previous/new`; `ScanCandidate` nested and flat shapes, null nutrition | Use payloads recorded from `backend/tests` |
| C3 | `OfflineQueue`: persistence across instances, FIFO replay, duplicate key stored once, drop after 8 failures or 14 days, stop on offline | Needs an `APIClient` with a `URLProtocol` stub |
| C4 | `APIClient`: one refresh for N parallel 401s, refresh rejection clears the session, network failure keeps it, retry only for idempotent or keyed requests, `Retry-After` honoured, `ai_budget_exceeded` not retried | `URLProtocol` stub |
| C5 | `ProposalApplier`: range checks, stale `from`, protected medical fields, allergies only grow; `ScanItemDraft` scaling and 10 kcal rounding; `OilAmount` ranges | Pure |
| C6 | `CoachText.render` strips links; `SafetyCheck` flags emergency wording with curly apostrophes and not "breaststroke" | Pure |
| C7 | `ProfileSyncPatch` and `DailySummarySync` only include consented fields, drop out-of-range values, `cleared` encodes nulls | Pure |
| U1 | Signed-in chat against a stub server: stream, stop, retry, proposal accept and reject | Needs a stub server or `-uiTestStubAPI` |
| U2 | Offline chat: airplane mode shows today's numbers; a rejection queues and syncs | |
| U3 | Memory: list, edit marks confirmed, swipe delete, turn memory off | |
| U4 | Scan review with a fixture result, editing grams, answering oil, save hands an estimate | Inject a fixture via launch argument |
| U5 | Accessibility audit of Coach, Privacy and Scan | Extend `test04` |

## 4. Manual checks on a physical iPhone

| ID | Check |
|---|---|
| M1 | Deny all HealthKit reads: Today and Journey show neutral empty states, no errors |
| M2 | Revoke HealthKit access in Settings and delete samples in Health: FORM shows missing, never zero |
| M3 | Sign in with Apple, then revoke FORM in Settings, Sign in with Apple: next launch is signed out |
| M4 | Camera scan in daylight and low light; the photo uploaded has no GPS (inspect server request in a debug proxy) |
| M5 | Delete account: server returns 204, app returns to onboarding, Keychain empty (reinstall shows signed out) |
| M6 | Background and kill the app mid-reply: the message shows "Stopped" and can be retried |
| M7 | VoiceOver through Coach, consent and deletion; Dynamic Type at the largest size |

## 5. Performance (brief: measure, don't invent)

Nothing has been measured yet. To do with Instruments and MetricKit on a device: launch time,
Today and Journey scrolling, chart rendering with a year of data, local logging latency, scan
downsampling time and peak memory for a 48 MP photo, SSE streaming CPU, battery over a day of
normal use. Record results here with device, iOS version and date.
