# Install FORM on your iPhone — from Windows, no Mac

Everything below happens in a web browser plus the TestFlight app on your phone.

## One time (≈ 30 minutes + Apple's approval wait)

1. **Join the Apple Developer Program** ($99/year): https://developer.apple.com/programs/enroll/
   — enrol as an individual. Approval can take up to 48 hours.
2. **Find your Team ID:** developer.apple.com › Account › Membership details (10 characters).
3. **Register the app ID:** developer.apple.com › Certificates, IDs & Profiles › Identifiers › `+` ›
   App IDs › App › Bundle ID `app.form.coach` › tick **HealthKit** › Register.
4. **Create the app record:** appstoreconnect.apple.com › Apps › `+` › New App › iOS, name "FORM"
   (any free name), bundle ID `app.form.coach`, SKU `form-coach`.
5. **Create an API key:** App Store Connect › Users and Access › Integrations › App Store Connect API ›
   Team Keys › `+` › name "github", access **Admin** › Generate › **Download** the `.p8` (only once).
   Note the **Key ID** and **Issuer ID**.
6. **Add GitHub secrets:** repo › Settings › Secrets and variables › Actions › New repository secret:
   - `APPLE_TEAM_ID` — from step 2
   - `ASC_KEY_ID`, `ASC_ISSUER_ID` — from step 5
   - `ASC_KEY_P8_BASE64` — in Windows PowerShell:
     `[Convert]::ToBase64String([IO.File]::ReadAllBytes("$HOME\Downloads\AuthKey_XXXX.p8"))`
7. **On the iPhone:** install **TestFlight** from the App Store and sign in with the same Apple ID.

## Every time you want a new build on the phone

GitHub › Actions › **TestFlight (manual)** › Run workflow. After ~15–25 min the build appears in
App Store Connect › TestFlight (processing can take a few minutes, occasionally hours). Add yourself
as an internal tester once; TestFlight then offers each new build. Builds last 90 days.

## Free alternative (stopgap)

Without the $99 program, a free Apple ID can sideload for 7 days at a time using a Windows tool such
as Sideloadly. HealthKit is allowed on free provisioning, but whether these tools keep HealthKit
entitlements is unverified — treat it as a preview only.

## What to verify on the device (simulators can't)
- Apple Health permission sheet appears and steps/weight show up on Today/Journey.
- Whether ShutEye writes sleep to Apple Health on your phone: Health › Sleep › Data Sources.
- Dynamic Type at the largest sizes, VoiceOver on the charts, Reduce Motion.
