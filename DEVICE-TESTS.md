# Milestone 1 device tests

16 December 2026 · iPhone 17 Pro · iOS 27.2.1 · Xcode 27.2 (27B52) · iOS SDK 27.2

| Action | Expected | Observed | Result |
| --- | --- | --- | --- |
| Select the paired physical iPhone and build Debug | Signed native app | Xcode built and signed both builds with automatic provisioning | Pass |
| Install and launch build 1 with developer logging | Launch message on Mac | `[Launch] THIP launched. Version 0.1 (build 1)` at 20:46:20 UTC | Pass |
| Change the version line and build number, rebuild and install over build 1 | Updated app and log | `[Launch] THIP launched. THIP 0.1 · Build 2` at 20:46:38 UTC, updated line confirmed by owner | Pass |
| Unplug, dismiss THIP in the app switcher and tap its Home Screen icon | Opens independently and shows both lines | Owner confirmed Home Screen relaunch with “Hello iPhone” and “THIP 0.1 · Build 2” | Pass |
| Use only the physical device workflow | No simulator needed | Both installs used the iPhone destination without installing or starting a simulator | Pass |

Reproduce with the [README](README.md). No Screen Time features were tested.

# Milestone 2 device tests

16 December 2026 · iPhone 17 Pro · iOS 27.2.1 · Xcode 27.2 · build 3

Read [recovery instructions](README.md#before-testing-and-recovery) first.
Check baseline access, tap THIP and approve individual access. After each
test cycle use unlock and confirm restoration. Stop if recovery fails.

| Reproduction | Expected | Actual | Result |
| --- | --- | --- | --- |
| Build, inspect profile and signature, install | Family Controls enabled | Entitlement true in both, signature verified and device accepted installation | Pass |
| Launch from Mac while locked | iOS requires unlock | Launch declined because phone locked | Pass |
| Tap THIP and approve individual Screen Time access | Permission granted and shields configured | Owner screenshot shows request at 20:50:46, Approved and lockeded at 20:50:57 | Pass |
| Try a restricted app, return to THIP and tap unlock | Blocking works, THIP remains accessible and access returns | Owner confirmed the cycle worked. Screenshot shows unlocked and settings cleared at 20:51:26. Specific apps and shield buttons were not reported. | Pass |
| Tap THIP again while lockeded | Repeat safe | — | Not tested |
| Open a blocked app | Default shield prevents use without offering extra time | Owner confirmed the app shield also showed only OK. Specific app not identified. | Pass |
| Compare social, entertainment and game apps | Record coverage by category | Categories not individually confirmed | Unverified |
| Visit a website while lockeded | iOS blocks the page | Owner screenshot at 20:53 shows “Restricted” with only OK visible. No Ignore Limit or One More Minute option shown. | Pass |
| Compare Safari and another browser | Record coverage separately | Browser not identified in screenshot | Unverified |
| Tap OK on the website and app shields | No immediate extension or bypass | Only OK visible on both. Result of tapping it unconfirmed. | Unverified |
| Open Photos, Camera, Messages, Mail and App Store | Record coverage individually | — | Not tested |
| Inspect Settings, Siri, Spotlight, widgets, notifications and Control Centre | Settings available, note other access | — | Not tested |
| Inspect Phone and lock screen Emergency option without calling | Emergency access available | — | Not tested |
| Open THIP specifically from the Home Screen while restricted | unlock available | Owner could use unlock. Launch route unconfirmed. | Unverified |
| Background, force-close, lock, unlock, reopen | Shields persist, status reconciles | — | Not tested |
| Disconnect Mac, go offline, restart, test shields and unlock | Restrictions persist and recovery works | — | Not tested |
| Tap unlock twice and retry the same apps and sites | Baseline access restored | — | Not tested |
| Revoke THIP access in Screen Time, reopen, retry | Fallback restores access, no false lockeded status | — | Not tested |
| Compare pre-existing Screen Time limits after unlock | Unchanged | — | Not tested |

# Milestone 3 device tests

16 December 2026 · iPhone 17 Pro · iOS 27.2.1 · Xcode 27.2 · build 4

Follow [setup and recovery](README.md#setup-and-recovery). Never record the recovery code.

| Reproduction | Expected | Actual | Result |
| --- | --- | --- | --- |
| Inspect entitlements, install, launch | NFC TAG and Family Controls, app opens | Signed build verified, device reported build 4 and launch succeeded | Pass |
| Name and scan one sticker twice, save | Matching identity accepted | Owner confirmed successful setup | Pass |
| Scan different stickers during registration | Registration rejected | — | Not tested |
| Test lock, enter incorrect code | Apps remain shielded | — | Not tested |
| Enter correct code, verify access, finish setup | Access restored and manual button removed | Owner confirmed recovery worked. Build 5 loaded completed setup. | Pass |
| THIP, force-close, reopen | Key persists, replacement unavailable | — | Not tested |
| Cancel, time out, try wrong or unsupported sticker | Each leaves shields active | — | Not tested |
| Scan matching key | Access restored | Owner confirmed sticker unlock worked | Pass |
| Repeat offline with key and recovery code separately | Both routes work without network | — | Not tested |
| Compare walking to sticker with Settings bypass | Sticker feels easier | — | Not tested |

Mac checks passed for matching and mismatched identifiers, empty identifiers,
family separation, code normalisation and rejection, and persisted key round trip.
These checks do not exercise the NFC radio or Screen Time enforcement.

# tenp · build 5

16 December 2026 · iPhone 17 Pro · iOS 27.2.1 · Xcode 27.2

| Reproduction | Expected | Actual | Result |
| --- | --- | --- | --- |
| Install over build 4 and launch | tenp uses existing app identity | Device reported tenp 0.1 build 5 and successful launch | Pass |
| Read persisted activity log after update | Key and completed recovery setup retained | Key loaded, setup complete, permission approved and both policies clear at 21:04:27 UTC | Pass |
| Run lock and scan cycle, reopen, tap Export log and save to Files | Chronological text file with scan and unlock steps | — | Not tested |

Mac checks passed for 500-event retention, reload, exported ordering and separation from sticker data.

## Sticker on a hard drive · 16 December 2026

Build 5 on iPhone 17 Pro, iOS 27.2.1. After mounting the sticker on a drive,
two active readers ended in cancellation at 21:08:22 and 21:08:59 UTC without
a tag detection. Shields persisted after cancellation and a rejected code.
A valid code cleared both policies at 21:09:58. No sticker mismatch was logged.

Build 6 installed. While unlocked, tap Test sticker. Compare the same tag and
phone position on and away from the drive if removable without damage.
Expected result off metal is a saved key match with no settings changes.
Physical comparison pending.

## Build 7 · Weekly schedules and delayed recovery

16 December 2026 · iPhone 17 Pro · iOS 27.2.1 · Xcode 27.2

The owner reports Phone and Messages remain accessible during blanket shielding.
No app exceptions were added. The Mac tests cover merging, weekday gaps, overnight
windows, timed recovery after state reload, manual locks and delayed callbacks.

| Reproduction | Expected | Actual | Result |
| --- | --- | --- | --- |
| Sign app and embedded monitor, update build 6 | Device accepts build 7 | Signature verified and installed app listed as tenp 0.1 build 7 | Pass |
| Save a short window starting soon and leave tenp | App shield starts then ends on device use | — | Not tested |
| Overlap two windows, scan in first and cross second start | Unlocked until next separate window | — | Not tested |
| Start wait, terminate tenp, use phone after 10 minutes | Access restored, reopen if callback delayed | — | Not tested |
| Restart device or change time zone | Local weekly rules reconcile | — | Not tested |
| Edit, disable, delete, try overnight interval | Only configured windows apply | — | Not tested |
| Enable developer mode while unlocked | Main log appears, Settings shows emergency instructions | — | Not tested |

## Build 8 · 16 December 2026

The app and monitor passed signature verification. The compiled catalog contains
the supplied SVG, AccentColor and AppIcon. The iPhone 17 Pro reported tenp 0.1
build 8 installed and launched. The icon preview was inspected on the Mac.
On-device layout in light and dark appearance remains unverified.

## Share a whole schedule

1. Set up two iPhones with different stickers, touch units and schedules. Include an overnight rule and a disabled rule on the sender.
2. Tap **Share entire schedule** and choose AirDrop. On iOS 17 or later, also try bringing the phones together. Accept on the other phone with THIP closed, then repeat with THIP open.
3. Check the preview and cancel. Confirm the original schedule remains. Repeat and replace it. Verify every rule and enabled state, and confirm the recipient keeps their own unit, sticker and history.
4. Verify an active time locks immediately on confirmation and the recipient’s sticker unlocks it. Confirm a locked recipient cannot replace a schedule. Edit the sender’s times and verify the recipient’s copy stays unchanged.

## House setup

1. Open **Settings → House setup** while unlocked. Pick Bathroom and a floor. Verify the eight-second reading, then tap **Okay**. Cancel a reading and retry it. Try Bluetooth off and on.
2. Mark a hallway and landing, change floors and record two bedrooms. Verify that connectors skip recording, the second bedroom gets a unique name and review preserves the walk order. Rename a room and relaunch.
3. Start **Test walk** with no selected apps. Tap **Correct** on a match and stay in the room. Expect a new prompt only after recognising another room. Choose **Wrong room**, pick the actual room and hold still for eight seconds. Cancel and retry. Tap the calculating circle to report a missed room.
4. End the test. Choose two apps for Bathroom and tap **Done** in the picker. Confirm the count and checkmarks after reopening the room and relaunching THIP. Cancel a change and verify the original choices persist. Walk into the bathroom with THIP open, then verify both apps are blocked and a third app opens. Walk into another recorded room and check access returns. Repeat with a fixed lock active and check the fixed lock still applies.
5. On iOS 26 or later, repeat with the Live Activity visible and the phone locked during the move. If detection pauses, reopen THIP and verify fresh room readings update access.
6. Swipe left on the room and tap **Clear selection**. Reapply the choices, remove Bathroom in review and verify its restrictions clear. Reopen House setup and check the other rooms and selections.
