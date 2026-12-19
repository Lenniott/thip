# thip · App Store preparation

## Family Controls distribution

Request [distribution access](https://developer.apple.com/contact/request/family-controls-distribution) for the five identifiers individually. Use the same developer team as the installed app.

| Target | Bundle identifier |
| --- | --- |
| thip | `com.benjaminmizrany.tenp.b126eb4fc` |
| TenpMonitor | `com.benjaminmizrany.tenp.b126eb4fc.monitor` |
| TenpShield | `com.benjaminmizrany.tenp.b126eb4fc.shield` |
| TenpReport | `com.benjaminmizrany.tenp.b126eb4fc.report` |
| TenpReminder | `com.benjaminmizrany.tenp.b126eb4fc.reminder` |

### Shield configuration extension (build 26)

TenpReminder displays the user's chosen activity name when Screen Time blocks an app or website. It reads the saved unit from the same App Group as the usage report. Enable Family Controls for distribution and the shared App Group on this new identifier before signing.

### Main app request draft

thip helps adults limit distractions on their own iPhones. The device owner grants individual Screen Time authorisation and chooses when to apply restrictions manually or through weekly schedules. ManagedSettings shields supported app and website categories in a named store. The owner can clear thip’s restrictions by scanning their own NFC sticker, entering a recovery code or completing a ten-minute wait. Scheduled restrictions also expire at the end of each window. The app does not access browsing histories, monitor another person, collect usage reports or transmit activity data.

### Monitor request draft

The Device Activity Monitor extension needs Family Controls to apply and remove thip’s own ManagedSettings shields while the main app is closed. It checks locally configured weekly time windows and recovery deadlines in a shared App Group. Overlapping windows merge, and an early unlock is honoured through the current window. The extension does not report device activity or send data off the device.

### Shield action extension

This extension closes the shielded app or website when a button is tapped. It records counts on the device using opaque app and category tokens. Website taps are grouped together. The owner can review the last 50 lock sessions, see how early they unlocked and compare restriction button taps across sessions.

## Proposed listing

**Name** thip

**Subtitle** Focus with an NFC sticker

**Category** Productivity

**Price** Free

**Keywords** focus,screen time,distraction,habits,unplug,lock,limit,offline,concentration

### Description

Put a little distance between you and a distraction. With thip, an ordinary NFC sticker becomes a physical key for the apps and websites you want to spend less time using.

Scan your sticker twice, save your recovery code and test the sticker before sticking it down. A shelf in another room works well. Avoid metal surfaces.

Lock supported apps and websites now or choose days and times for weekly breaks. Overlapping schedules join together. Separate windows leave you free to use your phone in between.

To finish early, open thip and scan your sticker. If you lose it, use your recovery code or start a ten-minute wait.

You’ll need an NFC-capable iPhone, a compatible NFC sticker with a stable identifier and Screen Time permission. The sticker is separate. iOS controls which apps can be restricted and can delay scheduled changes until you use your device.

No account, subscription or advertising.

### Review notes

No sign-in. Use a physical iPhone and a compatible MIFARE or ISO 15693 sticker with a stable identifier. The sticker can be blank. Register it with two scans, save the generated code, approve individual Screen Time access and test recovery by entering the saved code. Confirm restoration. Tap Lock, choose a duration and tap Start lock. Try a restricted app and tap its shield button. Return to thip to see the attempt count. Tap Scan to unlock and scan the same sticker. For recovery, use Settings → Lost NFC. The Log tab shows recent sessions.

## Before submission

- Confirm all five distribution entitlements and App Store signing. Create or verify the iOS record in [App Store Connect](https://appstoreconnect.apple.com/apps) using the main identifier.
- Confirm the seller, rights, age rating, privacy and export compliance answers with the account holder. Choose manual release for first review.
- Publish support and privacy pages, including a support contact. Match the in-app policy in THIP/PrivacyPolicy.swift.
- Add screenshots from a physical iPhone with no recovery code or private identifiers. Prepare an NFC walkthrough for the reviewer.
- Test recovery, background schedule start and end, and the countdown with thip closed. Check the device test log for remaining cases.
- Use Xcode Organizer to validate and upload the signed build, then attach it to the listing and submit for review.
