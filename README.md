# THIP

Touch humans, ignore phones

Build 10 · Weekly schedules, one NFC sticker, recovery code and delayed recovery. See [device tests](DEVICE-TESTS.md). The weekly windows below supersede the original activation-only milestone 4. All matching is local.

## Weekly schedules

Complete the sticker and recovery test, then tap **Add schedule**. Choose From,
To and the days the lock starts. Saving a current window can lock immediately.
Tap a row while unlocked to edit, disable or delete. An earlier end time means
the following day. Overlaps and touching intervals merge. A gap releases the
scheduled lock. Manual locks use a chosen duration.

A successful scan, code or finished wait skips the current merged window.
Use **Settings → Lost NFC → Wait 10 minutes** for recovery without a code.
The deadline survives closing tenp. An earlier scheduled end still wins.
Schedules and key replacement are unavailable while locked. One sticker
can be registered at a time. Each habit can keep up to two apps available during its locks.

The app and Device Activity monitor share an App Group and the existing
named shield store. Each distinct clock boundary starts a daily monitor
that checks the local weekly plan. The ten-minute wait uses a one-off
monitor starting at the deadline. The monitors run longer than the
[minimum interval](https://developer.apple.com/documentation/deviceactivity/deviceactivitycenter/monitoringerror/intervaltooshort).
[iOS can delay callbacks](https://developer.apple.com/documentation/deviceactivity/deviceactivityschedule/nextinterval)
until device use. Reopen thip to reconcile. If iOS refuses more monitors,
reduce the number of distinct times. System apps can remain accessible.

## Export diagnostics

In a Debug build while unlocked, enable **Settings → Developer mode** in tenp. Return to the main screen and open **Activity log → Export log** and use the iOS share sheet
to save or share `tenp-log.txt`. The screen shows newest events first. The
file lists up to 500 events in chronological order with UTC timestamps and
version information. Earlier in-memory events cannot be recovered. The log
records registration, NFC sessions, recovery outcomes, permission and shield
changes, and app lifecycle events. It excludes sticker names, tag identifiers,
recovery codes and browsing history. Only share it if comfortable disclosing
the timing of these actions. No automatic upload occurs.

The app displays as tenp. The original project, scheme, bundle identifier and
named settings store remain in place for compatibility with installed builds.

## House setup

Open **Settings → House setup** while unlocked. Tap a room tile and choose
the starting floor. Hold still for eight seconds in the centre of the room.
Tap **Okay**, then choose the next room when you get there. Hallway and Landing
mark the walk without taking a reading. Use **Change floor** when needed.
Tap **Finish recording** to review the rooms, rename them or remove entries.

During **Test walk**, tap **Correct** to acknowledge a match. For a wrong
match, tap **Wrong room** and choose the room you’re in. Tap the calculating
circle to report a missed room. Both paths take an eight-second reading to
improve recognition. End the test and use **Choose apps** to select the apps
to block in each room. Tap **Done** in the Screen Time picker to save.
Swipe left on a room in the app list to clear its selection.

Room recognition requires iOS 17 or later. On iOS 26 or later, THIP can use a
Live Activity to try to keep monitoring in the background. If iOS pauses
detection, the last block stays in effect. Reopen THIP after leaving the room
to refresh it.

## Setup and recovery

1. Test only when you can interrupt app access. Start with a working app and
   website. If upgrading with active build 3 shields, use **Unlock (setup only)** first.
2. Choose **Register sticker**, enter a name and tap **Scan sticker**. Hold the
   top edge of the phone by one sticker. Move away and use **Scan again to confirm**.
   Both scans must return the same identity. Use a stable MIFARE-compatible
   or ISO 15693 sticker. Blank compatible stickers work without writing NDEF.
   Randomised IDs, other tag families and tag cloning are outside the design.
3. Write down the displayed recovery code and keep it away from the phone,
   ideally with someone you trust. Confirm and save. thip stores only hashes
   of the tag identifier and recovery code alongside the name and setup flag
   in a protected local file excluded from backup. No codes go to the activity log.
4. Choose **Test recovery by locking**. Screen Time approval activates shields.
   Try an incorrect code first, check a blocked app, then enter the saved code
   and tap **Unlock with code**. Spaces, hyphens and case are optional.
   If the test fails, use **Unlock (setup only)**. Check the app opens again
   before tapping **Access restored — finish setup** to remove manual unlock.
5. Tap **Lock**. Verify blocking, then use **Scan to unlock** and the registered sticker.
   A cancelled scan or different tag should leave the shields in place.
   The saved code still works if you lose the sticker. To rotate the code or
   replace the sticker, register again while unlocked and repeat recovery testing.
   The old key and code remain valid until you save the replacement.
6. If thip cannot be opened or recovery fails, go to **Settings → Screen Time →
   Apps with Screen Time Access** and disable access for **thip** only. Verify
   normal access before continuing. Leave other limits alone. Clear shields
   before replacing a build. Rebuild if the development signature expires.

**Locked** reports stored settings. Check actual enforcement on the phone.
[Screen Time permission](https://developer.apple.com/documentation/familycontrols/authorizationcenter/authorizationstatus)
may initially be undetermined on relaunch. Unlock options depend on the named
store’s shield settings, independently of the displayed permission.

## Run from Xcode

1. Open `THIP.xcodeproj` in full Xcode (tested with 27.2). Use the **THIP**
   scheme. The project targets iPhone running iOS 17 or later. No simulator,
   additional runtime or package installation is needed.
2. Connect the unlocked iPhone by USB. Accept Trust and enter the passcode
   on the phone if prompted. Select the physical phone as the run destination.
   If pairing needs attention, check Xcode's device window. If prompted, enable
   Developer Mode in Settings → Privacy & Security on the phone, restart and
   confirm. See Apple's [device setup](https://developer.apple.com/documentation/xcode/running-your-app-on-simulated-or-physical-devices)
   and [Developer Mode guide](https://developer.apple.com/documentation/xcode/enabling-developer-mode-on-a-device).
3. In the THIP target under Signing & Capabilities, keep automatic signing
   and the development team. If necessary sign in under
   Xcode → Settings → Accounts with the Apple account for that team.
4. Press ⌘R. Show the debug area with ⇧⌘Y and filter the console for
   `thip launched`. Check the build number below the on-device activity log.
5. For changes, save the Swift file, stop with ⌘. and run again with ⌘R.
   Check that Signing & Capabilities includes Family Controls and Near Field
   Communication Tag Reading. All three targets require the same App Group and Family Controls. Check both the signed app and profile for
   `com.apple.developer.family-controls` and the NFC reader format `TAG`.

## Repeat the terminal test

Run from the project folder with the paired phone unlocked. The export selects
full Xcode only for this shell. Copy the physical phone's identifier from the
device list into the quoted value below. The commands sign, install and start
thip with logs attached. Control-C ends the session.

```sh
export DEVELOPER_DIR=/Applications/Xcode.app/Contents/Developer
xcrun devicectl list devices
PHONE='replace-with-physical-device-identifier'
xcodebuild -project THIP.xcodeproj -scheme THIP -configuration Debug \
  -destination "platform=iOS,id=$PHONE" -derivedDataPath DerivedData \
  -allowProvisioningUpdates -allowProvisioningDeviceRegistration build &&
xcrun devicectl device install app --device "$PHONE" \
  DerivedData/Build/Products/Debug-iphoneos/tenp.app &&
DEVICECTL_CHILD_OS_ACTIVITY_DT_MODE=YES xcrun devicectl device process launch \
  --device "$PHONE" --terminate-existing --console com.{name}.tenp.b126eb4fc
```

The Xcode project is ready to open. To change project settings permanently,
edit `project.yml` and run `xcodegen generate` (tested with 2.46.0).
Swift edits in the existing file need no regeneration.

## Local checks

From the project directory with full Xcode selected as above, compile and run
the standalone Swift checks for matching, code verification and persistence.

```sh
mkdir -p DerivedData
xcrun swiftc -D DEBUG Shared/Schedule.swift Shared/Habit.swift Brick/ScheduleFile.swift Shared/TouchTime.swift Brick/Sticker.swift Brick/ActivityLog.swift Brick/RoomPresence.swift Tests/main.swift -o DerivedData/StickerTests &&
DerivedData/StickerTests
```

## Check a sticker without locking

With thip unlocked, tap **Settings → Test sticker** and hold the top edge of the iPhone
against the registered sticker. This checks the saved key without replacing
it or changing shields. If no sticker is detected, try a non-metal surface.
For use directly on metal, choose a [ferrite-backed on-metal NFC sticker](https://learn.seritag.com/learn/using-nfc/on-metal-nfc-tags).

