# Read a reminder aloud on room entry

Hither can say “Take your keys” when it confirms you’ve entered a room with that reminder enabled. It uses the selected Apple voice to speak the saved message.

## Create a spoken reminder in Hither

1. On **Map**, tap a calibrated room and enter the message you want to hear.
2. Turn on **Enabled**. A text-only reminder uses speech automatically. If the room has a recording, turn on **Speak the text instead** to use the message and keep the recording available.
3. Tap **Preview spoken text** to hear the message, then save the rule. To change the shared voice, open **Map → Reminder settings**.
4. Walk into the room while **Live** is monitoring. Once Hither confirms the arrival, it reads the message if quiet hours and the room’s repeat delay allow it. Staying in the room does not repeat the reminder. Confirming a different room makes a later return eligible once the delay has elapsed.

## Implement the trigger and playback on iOS

1. **Pass a confirmed arrival to the action.** Listen continuously and use the confirmed room entry as the event. Keep the last confirmed room across restarts. Stale or uncertain sensor readings leave the room unknown and do not count as a departure. Hither checks floor eligibility and consumes the visit before checking quiet hours and the repeat delay, so a suppressed reminder does not play later during the same stay. [RoomAlerts.swift](Hither/RoomAlerts.swift)
2. **Speak the saved text.** On the main actor, resolve the saved voice identifier against the installed voices, create an `AVSpeechUtterance`, and assign its voice when available. Activate `AVAudioSession` with `.playback`, set `usesApplicationAudioSession` to `true`, and call `AVSpeechSynthesizer.speak(_:)`. Hither uses `.mixWithOthers` and retains the synthesizer until it finishes or is interrupted. Release the audio session afterward. [AlertSound.swift](Hither/AlertSound.swift) · [Apple speech synthesis documentation](https://developer.apple.com/documentation/avfaudio/avspeechsynthesizer) · [Apple playback category documentation](https://developer.apple.com/documentation/avfaudio/avaudiosession/category-swift.struct/playback)
3. **Deliver from the arrival callback.** Hither calls the audio player directly when the trigger is evaluated, then requests a local notification with no sound if playback was accepted. If playback cannot start, it requests a notification with a system sound for a text reminder. Treat that sound as a chime. Track playback requests, completion or interruption, and notification outcomes separately. [RoomAlerts.swift](Hither/RoomAlerts.swift)
4. **Handle detection and audio separately when the phone locks.** Hither sets the `audio` background mode in `project.yml`. That configures background playback. The room detector still needs execution time to deliver a new arrival, which Hither’s monitoring manages separately. If you change the build setting, run `xcodegen generate`. [project.yml](project.yml) · [Monitoring.swift](Hither/Monitoring.swift) · [Apple playback category documentation](https://developer.apple.com/documentation/avfaudio/avaudiosession/category-swift.struct/playback)

## Check on a physical iPhone

- Use **Test saved reminder now** to verify the saved text and selected voice. Then choose **Test in 10 seconds** and lock the phone immediately. This checks playback independently of room detection. If iOS suspends Hither past the test deadline, the test expires.
- Separately, with monitoring active and the phone locked, walk into the room and listen for the message. Stay there to check that it plays once. Enter a different room and return after the repeat delay to check that it can play again.
- Test a confirmed arrival during quiet hours and stay in the room until quiet hours end. The automatic reminder should stay silent throughout that visit. Manual previews and tests bypass quiet hours.
- Record whether you heard the full message and which audio output was active. A queued speech request or playback callback alone cannot establish audibility. Keep reminder text and raw device logs out of shared evidence.
