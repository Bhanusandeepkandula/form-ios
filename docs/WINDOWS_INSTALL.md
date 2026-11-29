# Install FORM on your iPhone from Windows (no Mac)

Researched 2026-11-29. Two routes; route A is the fastest.

## Route A (fastest): GitHub builds it, Sideloadly installs it
GitHub's cloud Mac compiles the app (`.github/workflows/sideload-ipa.yml`) into `FORM.ipa`. Sideloadly, a free Windows app, signs it with your Apple ID and installs it over USB.

**One time on Windows**
1. Install Sideloadly from https://sideloadly.io. Follow its setup note for iTunes and iCloud (it asks for the versions from Apple's website, not the Microsoft Store, so the USB drivers are present).
2. Use a USB cable that carries data. Unlock the iPhone and tap **Trust** when asked.
3. On the iPhone (iOS 16 or later): Settings > Privacy & Security > **Developer Mode** > on, then restart.

**Each install**
1. GitHub > `form-ios` > Actions > **Sideload IPA (free Apple ID)** > latest run > download the `FORM-ipa` artifact and unzip it to get `FORM.ipa`.
2. Open Sideloadly, drag in `FORM.ipa`, pick your iPhone, enter your Apple ID, click **Start**. Enter the 2FA code if asked.
3. On the iPhone: Settings > General > VPN & Device Management > your Apple ID > **Trust**.
4. Open FORM.

**Free Apple ID limits (Apple's rules)**
- The app stops opening after 7 days. Re-run step 2 to refresh.
- At most 3 sideloaded apps per device and 10 new app IDs per 7 days (FORM uses 4: the app, the widget, the watch app and its complications).
- No push notifications, no Sign in with Apple (this build leaves it out), so the AI coach's sign-in is unavailable in this build.
- HealthKit and App Groups are allowed for free accounts, but whether Sideloadly keeps them after re-signing is not verified. If Health access or widgets don't work, that's the cause.

### Apple Watch app (route A)
`FORM.ipa` carries a watch app inside it (`FORM.app/Watch/FORMWatch.app`, watchOS 10 or later) with two watch face complications, Energy and Water. It shows today's rings, water, next meal and workout, and can add water or log the next meal as eaten.

- **Pair the watch first.** The watch app installs through the iPhone's Watch app after FORM is on the iPhone. If it doesn't appear on its own, open Watch on the iPhone > My Watch > scroll to FORM > **Install**.
- **App IDs.** The watch app and its complications are two more app IDs (`app.form.coach.watchkitapp` and `app.form.coach.watchkitapp.complications`), so one install uses 4 of the 10 new app IDs a free Apple ID gets per 7 days. Refreshing the same build reuses them.
- **Sideloadly settings.** Leave any option that removes the watch app or app extensions (PlugIns) turned off. If the Sideloadly log says "Watch apps will be stripped from the IPA", it removed the watch app and only the iPhone app is installed.
- **Same 7-day limit.** The watch app expires with the iPhone app; refreshing with Sideloadly re-signs both.
- Whether a free Apple ID can install the nested watch app through Sideloadly is not verified (sideloadly.io couldn't be checked when this was written). If it fails, the iPhone app still works without it. TestFlight (route C) installs the watch app reliably.

## Route B (fully local): build on Windows with xtool in WSL
[xtool](https://github.com/xtool-org/xtool) is an open-source Xcode replacement that builds SwiftPM iOS apps on Linux or Windows via WSL, signs them with a free or paid Apple ID, and installs over USB.

What it needs:
- WSL with Ubuntu, Swift 6.4 for Linux, `usbmuxd`, and USB passthrough with USBIPD (or the iTunes relay in xtool issue #19).
- `Xcode.xip` downloaded from developer.apple.com with your Apple ID (several GB). `xtool setup` extracts the iOS SDK from it.
- FORM converted to xtool's layout (`Package.swift` + `xtool.yml`, PNG app icon instead of the asset catalog, widget declared as an extension). xtool 2.0 beta can also build Xcode projects.

Caveats:
- Apple's Xcode licence allows Xcode and its SDKs only on Apple-branded computers. Using the extracted SDK on a PC is outside that licence; decide for yourself.
- xtool 2.0 is in beta and doesn't support ExtensionKit-style extensions yet. Live Activities and the widget may need extra work.
- Password login with a free Apple ID uses private Apple APIs; the xtool docs suggest a throwaway Apple ID.

## Route C (paid, most reliable): TestFlight
$99/year Apple Developer Program. GitHub signs and uploads (`.github/workflows/testflight.yml`); you tap Install in TestFlight. See `docs/INSTALL_ON_IPHONE.md`.

## Not possible
- Xcode doesn't run on Windows, and Swift for Windows has no iOS SDK, so you can't compile an iPhone app natively on Windows.
- A macOS virtual machine on a PC breaks Apple's macOS licence and is unreliable; not recommended.
