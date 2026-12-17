import CoreNFC
import Combine
import Foundation

// Core NFC delivers callbacks on the main queue chosen below.
@MainActor
final class Scanner: NSObject, ObservableObject, @preconcurrency NFCTagReaderSessionDelegate {
    @Published private(set) var active = false
    @Published var message = ""
    private var successMessage = ""
    private var current: NFCTagReaderSession?
    private var handler: ((Data) -> String?)?

    func read(_ prompt: String, success: String = "Sticker recognised.", handle: @escaping (Data) -> String?) {
        guard !active else { return }
        guard NFCTagReaderSession.readingAvailable,
              let session = NFCTagReaderSession(pollingOption: [.iso14443, .iso15693],
                                                delegate: self, queue: .main) else {
            ActivityLog.shared.record("NFC unavailable.")
            message = "NFC is unavailable. If locked, use your recovery code."
            return
        }
        message = ""
        active = true
        current = session
        successMessage = success
        handler = handle
        session.alertMessage = prompt
        session.begin()
    }

    func tagReaderSessionDidBecomeActive(_ session: NFCTagReaderSession) {
        if current === session { ActivityLog.shared.record("NFC reader active.") }
    }

    func tagReaderSession(_ session: NFCTagReaderSession, didInvalidateWithError error: Error) {
        guard current === session else { return }
        message = error.localizedDescription
        switch (error as NSError).code {
        case NFCReaderError.readerSessionInvalidationErrorUserCanceled.rawValue:
            ActivityLog.shared.record("NFC scan cancelled.")
            message = "Scan cancelled. If nothing was detected, try the sticker away from metal."
        case NFCReaderError.readerSessionInvalidationErrorSessionTimeout.rawValue:
            ActivityLog.shared.record("NFC scan timed out.")
            message = "Scan timed out. Hold the top edge of the phone against the sticker, away from metal."
        default:
            ActivityLog.shared.record("NFC reader error \((error as NSError).code).")
        }
        reset()
    }

    func tagReaderSession(_ session: NFCTagReaderSession, didDetect tags: [NFCTag]) {
        guard current === session, let handle = handler else { return }
        guard tags.count == 1, let tag = tags.first else {
            ActivityLog.shared.record("NFC expected exactly one sticker.")
            fail(session, "Hold only one sticker near the phone.")
            return
        }
        let identity: Data?
        switch tag {
        case .miFare(let sticker):
            identity = Sticker.fingerprint(family: "miFare", id: sticker.identifier)
        case .iso15693(let sticker):
            identity = Sticker.fingerprint(family: "iso15693", id: sticker.identifier)
        default:
            identity = nil
        }
        guard let identity else {
            ActivityLog.shared.record("Unsupported or unreadable sticker.")
            fail(session, "Use a MIFARE or ISO 15693 sticker with a stable identifier.")
            return
        }
        ActivityLog.shared.record("NFC sticker detected.")
        if let error = handle(identity) {
            fail(session, error)
        } else {
            reset()
            session.alertMessage = successMessage
            session.invalidate()
        }
    }

    private func fail(_ session: NFCTagReaderSession, _ reason: String) {
        message = reason
        reset()
        session.invalidate(errorMessage: reason)
    }

    private func reset() {
        current = nil
        handler = nil
        active = false
    }
}
