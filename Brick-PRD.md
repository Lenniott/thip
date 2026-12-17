# Brick: Product requirements document

**Status:** Ready for feasibility development  
**Platform:** iPhone only  
**Implementation:** Swift, SwiftUI, Apple public APIs  
**Working name:** Brick

## 1. Product intent

Build a free iPhone app that helps the device owner interrupt unwanted phone use by making a physical change to their environment necessary to resume normal use.

The primary product is a scheduled app lockdown with a physical NFC key. A second, later use case is contextual reminders and automations using Bluetooth beacons.

### Problem

An ordinary app timer can be dismissed from the same phone that is causing the distraction. This makes it easy to continue using the phone without reconsidering the decision.

### Product principle

**The effort to bypass Brick on the phone should be greater than the effort to unlock it in the physical world.**

Brick is a behavioural intervention, not a tamper-proof security mechanism. We do not need to defeat a determined device owner. We need to remove the immediate in-app override and make walking to a registered sticker the easier alternative.

Use an ordinary NFC sticker. Do not require cryptographic authentication, specialised hardware or a subscription. Emergency and deliberate recovery must remain possible.

### Target user

An adult managing their own iPhone usage, rather than a parent managing a child's device or an organisation managing employee devices.

## 2. Intended product experience

1. The user installs and opens Brick.
2. The user grants the required Screen Time permissions.
3. The user scans and registers an NFC sticker, names it and places it away from where they normally use their phone.
4. The user selects when Brick should activate: a date and time, or a recurring day and time. They can also activate it manually.
5. At the scheduled time, iOS blocks access to supported apps and websites.
6. Tapping a blocked app displays an iOS shield. There is no immediate option to ignore the restriction.
7. The user opens Brick, starts the NFC scan and visits their registered sticker.
8. Scanning the matching sticker clears Brick's restrictions and restores normal access.
9. If the sticker is lost, a deliberate recovery route is available.

The long-term product can also block a selected set of apps instead of all supported apps.

### What "bricked" means

Maximum useful app and website restrictions available to a normal, individually authorised iOS app, while preserving Brick and emergency access. This is not a literal device lock, a replacement Home Screen or a guarantee that every system function stops working. iOS owns the restriction mechanism.

## 3. Development sequence

Build from scratch in small, verified milestones. **Implement milestone 1 first. Stop when the acceptance criteria pass and ask the user to confirm. Do not implement later milestones in advance.**

Milestones 1 and 2 form the feasibility prototype. Milestones 3 to 5 form the first usable NFC lockdown product. Later features must not delay the feasibility prototype.

### Milestone 1: Mac to iPhone deployment

**Objective:** Establish a repeatable build, installation and debugging workflow using the user's actual iPhone.

Inspect the existing environment before changing anything. The user has an Apple Silicon Mac and intends to connect their iPhone physically by USB. Do not assume Xcode is installed or the device is paired. If this agent cannot access the actual Mac, provide clear instructions for the user to perform locally; do not pretend to have tested the phone.

Implementation:

- Create an iOS App project using Swift and SwiftUI.
- Use a unique bundle identifier and configure Xcode signing with the user's development team.
- Choose the connected iPhone as the run destination.
- Guide the user through device trust and Developer Mode if required.
- Deploy a minimal app with the name Brick, the text "Hello iPhone" and a visible build version.
- Use the generated app icon or a simple placeholder; no branding work yet.
- Log app launch using Apple's logging APIs.
- Document the exact steps to rebuild and view logs on the Mac.

Acceptance criteria:

- [ ] Xcode recognises the iPhone and the project builds without errors.
- [ ] Brick appears on the physical iPhone Home Screen.
- [ ] Tapping Brick opens the expected native screen.
- [ ] App launch logs are visible on the Mac.
- [ ] Changing the screen text and rebuilding updates the installed app.
- [ ] The installed app opens after the Mac is disconnected (while signing remains valid).
- [ ] No simulator or optional simulator runtime is required.

**Gate:** Obtain the user's confirmation before starting milestone 2.

### Milestone 2: Brick / Unbrick

**Objective:** Demonstrate real iOS-enforced app restrictions using two buttons before introducing NFC or schedules.

#### Interface

One native SwiftUI screen, using standard components:

- Title: Brick.
- Screen Time authorisation status.
- Restriction status: Unbricked, Bricked, Unknown or Not authorised.
- Brick button.
- Unbrick button.
- Concise debug log with timestamps and errors.

Request individual Screen Time authorisation when needed. If authorisation is denied or revoked, do not claim the phone is bricked. Provide a clear retry route. Use the native permission prompt.

#### Functional requirements

| ID | Requirement |
|---|---|
| B-01 | Brick requests individual Screen Time authorisation using FamilyControls. |
| B-02 | With authorisation granted, pressing Brick applies blanket app and website shielding through ManagedSettings. |
| B-03 | Restricted apps cannot be used through their normal launch paths. iOS presents its default shield. |
| B-04 | No direct grant of extra access or ignore-limit action is provided by Brick on the shield. Verify the default behaviour on the device. |
| B-05 | Brick itself remains accessible from the Home Screen. |
| B-06 | Restrictions remain active when Brick is not in the foreground. |
| B-07 | Opening Brick and pressing Unbrick removes only restrictions owned by Brick. Normal access returns, subject to any unrelated existing Screen Time restrictions. |
| B-08 | The buttons are safe to press repeatedly. The screen reconciles current authorisation and stored restrictions on launch and foreground return. |
| B-09 | No internet connection or backend is required for manual locking and unlocking. |
| B-10 | The UI reports errors and distinguishes attempted restrictions from verified enforcement. A local Boolean is not proof that iOS enforced a restriction. |

The initial Unbrick button is a deliberate prototype escape hatch. Do not remove it during milestone 2.

#### Technical hypothesis

Use Apple's Screen Time APIs, not a simulated lock screen, overlay or timer inside the app.

- `FamilyControls.AuthorizationCenter`: request individual authorisation for the consenting device owner.
- `ManagedSettings.ManagedSettingsStore`: use a dedicated named store so Brick never clears unrelated restrictions.
- `ShieldSettings.applicationCategories`: apply the blanket policy. Apple documents that the controlling app is exempt.
- `ShieldSettings.webDomainCategories`: apply blanket website shielding where supported.
- Use the system's default shield initially. Only investigate Shield Action or Shield Configuration extensions if testing shows the default shield is unsuitable. They are not required as pre-emptive work.

Illustrative starting point (not compiled or device-tested):

```swift
import FamilyControls
import ManagedSettings

let store = ManagedSettingsStore(named: .init("brick"))

@MainActor
func authorise() async throws {
    try await AuthorizationCenter.shared
        .requestAuthorization(for: .individual)
}

@MainActor
func brick() {
    // Call only after checking current authorisation.
    store.shield.applicationCategories = .all()
    store.shield.webDomainCategories = .all()
}

@MainActor
func unbrick() {
    store.clearAllSettings()
}
```

Before implementing, inspect the actual Xcode/SDK version and verify the Family Controls capability and signing entitlement. Individual authorisation requires iOS 16 or newer; use a deployment target supported by the actual device and APIs. Free development provisioning may not support required capabilities. If blocked, report the precise issue and ask before incurring any cost. A free app for users does not imply a free Apple development or distribution account.

#### Safety and recovery

- Keep the Unbrick button available while the prototype is restricted.
- Document the fallback of revoking Screen Time authorisation before testing blanket policies.
- Verify that emergency functionality remains available using safe inspection; do not place test calls to emergency services.
- Do not block Settings or attempt to prevent authorisation revocation as part of this prototype.
- Do not change the user's unrelated Screen Time configuration.
- If Brick itself cannot be opened or normal access cannot reliably be restored, stop and resolve that issue before continuing.

#### Physical-device test matrix

Record iOS version, test date, expected behaviour, actual behaviour, pass/fail/unsupported/not tested and reproduction steps. No simulator results count as device verification.

| Test | Expected or investigation |
|---|---|
| Open installed social, entertainment and game apps | Native shield; normal app usage blocked |
| Safari, another browser if installed, websites | Check practical coverage of app and web policies |
| Press each available shield button | No effortless time extension or immediate bypass |
| Photos, Camera, Messages, Mail, App Store | Record exactly which are shielded |
| Settings, Siri, Spotlight, widgets, notifications, Control Centre | Record remaining access; not an automatic failure |
| Phone and emergency access | Confirm safe recovery and emergency availability |
| Open Brick while bricked | Brick is accessible; Unbrick is actionable |
| Background, force-close, lock and unlock iPhone | Check persistence |
| Restart iPhone; disconnect Mac; go offline | Check persistence and ability to recover |
| Press Unbrick and revisit restricted apps | Brick-owned restrictions are cleared |
| Revoke authorisation via Settings | Verify fallback, record behaviour and whether UI updates |
| Previously existing Screen Time limits | Remain unaffected by Unbrick |

**Gate:** User confirms on the physical iPhone that Brick blocks the expected apps, remains accessible, and Unbrick restores access. Log limitations. If an immediate shield override defeats the intended behaviour, investigate a minimal native Shield Action extension before declaring success. Do not claim a complete brick if system functions remain usable.

### Milestone 3: Ordinary NFC sticker as physical key

**Objective:** Replace the easy Unbrick route with an intentional physical action.

- Use CoreNFC and the native foreground scanning experience.
- While unbricked, register one ordinary compatible NFC sticker. Store its stable readable identity locally (for example a unique NDEF record value, if appropriate to the tag and reader session).
- Name the sticker. Confirm successful registration by rereading it. Do not assume every NFC tag type exposes the same identifier.
- While bricked, offer Scan key instead of the free Unbrick button.
- Clear restrictions only on a matching scan or the deliberate recovery route.
- Wrong sticker, unreadable sticker, cancelled scan, timeout or missing permissions must not unlock the phone.
- Prevent accidental deletion or replacement of the registered key from Brick while bricked.
- Before removing manual Unbrick, implement and test a deliberate recovery mechanism. The initial proposal is a generated recovery code the user can give to a trusted person; no messaging integration required. Agree the exact recovery interaction with the user.
- No encrypted or authenticated NFC hardware. Tag copying is not a product concern at this stage.

Acceptance: Register, reject wrong tag, unlock with correct tag, recover with lost tag, repeat offline. Confirm the physical route feels easier than bypassing settings. Do not assume background NFC scanning silently unlocks a phone; start with a foreground scan in Brick.

### Milestone 4: Scheduled lockdown

**Objective:** Automatically activate Brick at dates and times chosen by the user.

- Support a one-off date and time and recurring day/time rules.
- Investigate DeviceActivityCenter, DeviceActivitySchedule and a DeviceActivityMonitor extension; share the dedicated named store and any necessary shared state.
- Apply shielding at the monitored interval start. Apple's callbacks may occur when the device is used during the interval, rather than exactly at the scheduled instant while idle. Measure actual behaviour.
- The end of the scheduling interval does not itself unlock Brick. The matching NFC key or recovery route does.
- Define scheduling as an activation event, not a continuous instruction to re-lock. After a successful scan, the same occurrence must not immediately re-brick the phone. The next occurrence may lock again.
- Test one-off and recurring schedules, app closed, screen off and subsequent device use, reboot, overlapping schedules, time zone changes, editing and disabling future occurrences.
- Use native DatePicker, Form and related controls.

Acceptance: On-device scheduled activation works reliably enough for daily use, with understood timing limitations. Physical unlock persists until the next intentional activation.

### Milestone 5: Selective restrictions

Provide a selectable mode: all supported apps or selected apps/categories. Use the native FamilyActivityPicker and the tokens returned by FamilyControls. Verify selected apps are blocked and unselected apps remain available. No custom app catalogue.

### Later: Beacons, location and reminders

Only after the NFC lockdown product is usable:

- Register Bluetooth beacons, with an iBeacon/CoreLocation feasibility test first. Investigate generic BLE via CoreBluetooth only if the hardware requires it.
- Detect entering/leaving beacon range and location geofences where iOS supports it.
- Send local notifications using UserNotifications.
- Allow a beacon to activate or remove restrictions or trigger a reminder.
- Combine time, date, location and beacon presence as conditions.
- Test background delivery, duplicate enter/exit events, permissions and unreliable proximity. No guarantee of exact distance or instant background events.
- Introduce a lightweight trigger/condition/action model only when more than one real use case requires it.

## 4. UI and engineering constraints

- Pure native Swift and SwiftUI. No JavaScript, WebViews, cross-platform frameworks or third-party UI libraries.
- Use native Button, Form, List, Toggle, DatePicker, NavigationStack, SF Symbols, system colours and typography.
- Standard iOS accessibility, Dynamic Type, and light/dark mode. No custom design system.
- Local-first. No backend, account, subscription, analytics, external data processing or cloud sync.
- Use public APIs only. No MDM, device supervision, jailbreak, parental authorisation or private APIs.
- Keep the source small and understandable. Separate restriction logic from the screen when implementing milestone 2. Do not build a generic rule engine or add extensions until needed.
- Prefer simple local state; add shared App Group storage only when a real extension requires it. Persist only what is needed. Do not write sensitive recovery codes to logs.
- Use Xcode for signing, build and debugging. Cursor or Xcode can be used for editing. The physical iPhone is the test environment.
- Inspect existing files, instructions and installed tooling. Explain commands and prerequisites before asking the user to run them. Do not install optional simulator runtimes.
- Keep a brief README with local setup, build/run procedure, current milestone, known issues and recovery instructions. Keep a device test log. Never mark a test passed without evidence from the appropriate environment.

## 5. Product limits and open decisions

- Individual Screen Time authorisation is intentionally revocable by the device owner. Deleting the app or changing permissions may defeat the restriction. This is acceptable if the normal physical unlock is easier.
- Applying .all() does not establish that every iOS system surface is inaccessible. Actual coverage is the primary feasibility finding.
- The default shield is preferred; its exact button behaviour needs testing.
- The final recovery interaction and whether a single or multiple keys should be supported are decisions for milestone 3. Do not over-engineer the prototype.
- Exact schedule semantics beyond a single activation per occurrence, and beacon hardware choice, can be refined when their respective milestones start.
- App Store distribution, branding, monetisation and advanced tamper resistance are out of scope.

## 6. Reference documentation

Use Apple's current documentation and the installed SDK. These links are starting points, not a substitute for testing.

- [Run on a physical device](https://developer.apple.com/documentation/xcode/running-your-app-on-simulated-or-physical-devices)
- [Developer Mode](https://developer.apple.com/documentation/xcode/enabling-developer-mode-on-a-device)
- [FamilyControls](https://developer.apple.com/documentation/familycontrols)
- [Family Controls entitlement and distribution](https://developer.apple.com/documentation/familycontrols/requesting-the-family-controls-entitlement)
- [ManagedSettings](https://developer.apple.com/documentation/managedsettings)
- [Application category shielding and controlling app exemption](https://developer.apple.com/documentation/managedsettings/shieldsettings/applicationcategories-swift.property)
- [Blanket shielding policy](https://developer.apple.com/documentation/managedsettings/shieldsettings/activitycategorypolicy)
- [ManagedSettingsUI](https://developer.apple.com/documentation/managedsettingsui)
- [DeviceActivityMonitor](https://developer.apple.com/documentation/deviceactivity/deviceactivitymonitor)
- [Schedule callback timing](https://developer.apple.com/documentation/deviceactivity/deviceactivityschedule/nextinterval)
- [CoreNFC](https://developer.apple.com/documentation/corenfc)
- [Background NFC constraints](https://developer.apple.com/documentation/corenfc/adding-support-for-background-tag-reading)
- [CoreLocation](https://developer.apple.com/documentation/corelocation)
- [UserNotifications](https://developer.apple.com/documentation/usernotifications)

## 7. Instruction to the development agent

Read this PRD and inspect the user's actual project and development environment. Begin milestone 1 only. Establish that a basic native app installs, launches and can be iterated on the physical iPhone. Stop and get user confirmation. Then implement and test Brick and Unbrick as described in milestone 2.

Do not build the entire product in one pass. The immediate goal is proving the development workflow and the actual iOS lockdown behaviour, not building a polished app.
