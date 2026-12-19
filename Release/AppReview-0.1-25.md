# THIP 0.1 (25) · Guideline 2.1

## Before sending

- Test the submitted build on a physical NFC-capable iPhone running the latest public iOS. Check that a supported app opens before locking, is restricted during the lock and opens after unlocking. Check scheduled start and end, code recovery and the ten-minute wait separately.
- Use a test device with no personal notifications or sensitive usage history. Start recording on the Home Screen, then launch THIP. Follow section 3 below. Show both scans, the permission request, recovery test, restriction screen, NFC unlock, restored access, Log and a schedule. Show the optional schedule export and import preview, then cancel the import. There are no account or purchase screens to demonstrate.
- Conceal the recovery code wherever it appears, including clipboard previews. Check the finished video for personal data. If the sticker is visible only offscreen, narrate when you hold the phone near it.
- Test the video link in a signed-out browser. Confirm the recording reflects build 25’s functionality and shows launch and setup. If the recording shows build 26’s personalised restriction screen, use a build 25 recording for this reply or submit build 26 for review. Confirm sections 5 and 6 with the account holder. Copy only the text below the divider into both Reply to App Review and App Review Information → Notes.

---

THIP 0.1 (25)

1. Physical iPhone recording

https://www.youtube.com/watch?v=APqxIIP2VY0

2. Purpose and audience

THIP helps adults take breaks from distracting apps and websites on their own iPhones. Users place an NFC sticker away from their usual seat. During a break, scanning the sticker to regain access gives them a moment to reconsider opening an app. Breaks can also end automatically.

3. Setup and review steps

Use an NFC-capable iPhone and one MIFARE or ISO 15693 sticker with a stable identifier. A blank sticker works without programming. No account, sign-in, demo credentials or sample files are needed.

- Launch THIP. If prompted to set a custom time unit, tap “Skip for now”.
- Tap “Register sticker”, enter a name such as Kitchen and tap “Continue”. Tap “Scan sticker” and hold the top of the iPhone near the sticker. Move it away, tap “Confirm with second scan” and scan the same sticker.
- Save the generated recovery code privately. Turn on “I saved my recovery code” and tap “Save sticker”.
- Tap “Start test lock” and approve individual Screen Time access when prompted. Tap “Enter recovery code”, enter the saved code, then tap “Verify and unlock” and “Finish setup”. If needed, “End test and unlock” stops the test.
- Tap “Lock”, choose a duration and tap “Start lock”. Open a supported third-party app and tap the button on the iOS restriction screen. Some system apps remain available.
- Return to THIP to see the attempt count. Tap “Scan to unlock” and scan the registered sticker. Reopen the restricted app to verify access. Return to THIP and tap “Log” to review the session.
- While unlocked, open Schedule → Add schedule. Choose days and future start and end times, then save. An active window can lock immediately. To try sharing, tap “Share entire schedule”, save to Files and open the .thipschedule file to preview it. Cancel to keep the current schedule.
- If the sticker is unavailable during a lock, open Settings → Lost NFC and enter the saved code or choose “Wait 10 minutes”.

THIP has no public posts, messaging or in-app community. Users can share schedule files through the iOS share sheet. Files contain only days, times and enabled status. THIP does not host a feed or provide user profiles to report or block.

4. Services and tools

THIP uses Apple Core NFC to read the sticker and Apple Screen Time frameworks (Family Controls, Managed Settings and Device Activity) for permission, restrictions, scheduling and usage reports. Data stays on the device unless the user chooses to share it. THIP has no backend, external login, advertising, analytics, payment or AI service.

5. Regional availability

THIP offers the same features and content in every region where it is available. Schedules follow the iPhone’s local time.

6. Regulated services and third-party material

THIP is a personal productivity app. It provides no regulated services and distributes no protected third-party content requiring separate authorization.

7. In-App Purchase

THIP has no in-app purchases, subscriptions or paid unlocks. The user supplies the compatible NFC sticker separately. THIP does not sell stickers in the app.
