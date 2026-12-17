import SwiftUI
import UIKit
import UniformTypeIdentifiers

struct RegistrationDraft: Codable {
    let name: String
    let identity: Data
    let code: String
    var generatedAt: Date? = Date()

    private static let file = URL.applicationSupportDirectory.appendingPathComponent("registration-draft.json")

    static func pending(for sticker: Sticker?) -> Self? {
        guard let data = try? Data(contentsOf: file),
              let draft = try? JSONDecoder().decode(Self.self, from: data) else { return nil }
        if sticker?.matches(draft.identity) == true, sticker?.accepts(code: draft.code) == true {
            try? discard()
            return nil
        }
        return draft
    }

    func write() throws {
        try FileManager.default.createDirectory(at: Self.file.deletingLastPathComponent(),
                                                withIntermediateDirectories: true)
        try JSONEncoder().encode(self).write(to: Self.file, options: [.atomic, .completeFileProtection])
        var file = Self.file
        var values = URLResourceValues()
        values.isExcludedFromBackup = true
        do {
            try file.setResourceValues(values)
        } catch {
            try? Self.discard()
            throw error
        }
    }

    static func discard() throws {
        do {
            try FileManager.default.removeItem(at: file)
        } catch CocoaError.fileNoSuchFile {
            // There is no draft to discard.
        }
    }
}

struct Registration: View {
    private enum Step: Int {
        case name = 1
        case scan
        case confirm
        case recovery

        var title: String {
            switch self {
            case .name: "Name your sticker"
            case .scan: "Scan your sticker"
            case .confirm: "Sticker detected"
            case .recovery: "Save your recovery code"
            }
        }

        var icon: String {
            switch self {
            case .name: "tag"
            case .scan: "wave.3.right"
            case .confirm: "checkmark.circle.fill"
            case .recovery: "checkmark.shield.fill"
            }
        }
    }

    @ObservedObject var restrictions: Restrictions
    @Environment(\.dismiss) private var dismiss
    @Environment(\.scenePhase) private var phase
    @StateObject private var scanner = Scanner()
    @State private var step = Step.name
    @State private var name = ""
    @State private var first: Data?
    @State private var code = ""
    @State private var generatedAt = Date()
    @State private var askToTest = false
    @State private var saved = false
    @State private var completed = false
    @State private var failure = false
    @State private var confirmDiscard = false
    @State private var discardFailed = false

    private var label: String { name.trimmingCharacters(in: .whitespacesAndNewlines) }
    private var recoveryMessage: String {
        "thip recovery code\nDate: \(generatedAt.formatted(date: .abbreviated, time: .omitted))\nCode: \(code)"
    }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 28) {
                    VStack(alignment: .leading, spacing: 12) {
                        Text("Step \(step.rawValue) of 4")
                            .font(.subheadline.monospacedDigit())
                            .foregroundStyle(.secondary)
                        Label(step.title, systemImage: step.icon)
                            .font(.title2.bold())
                            .accessibilityAddTraits(.isHeader)
                        ProgressView(value: Double(step.rawValue), total: 4)
                            .accessibilityHidden(true)
                            .padding(.top, 4)
                    }

                    switch step {
                    case .name:
                        TextField("Sticker name", text: $name, prompt: Text("e.g. Kitchen"))
                            .submitLabel(.continue)
                            .onSubmit(continueToScan)
                            .padding(16)
                            .background(Color(uiColor: .secondarySystemGroupedBackground),
                                        in: RoundedRectangle(cornerRadius: 16))
                        action("Continue", icon: "arrow.right", disabled: label.isEmpty, perform: continueToScan)
                    case .scan, .confirm:
                        scanStep
                    case .recovery:
                        recoveryStep
                    }
                }
                .frame(maxWidth: 520)
                .padding(.horizontal, 24)
                .padding(.top, 28)
                .padding(.bottom, 32)
                .frame(maxWidth: .infinity)
            }
            .background(Color(uiColor: .systemGroupedBackground))
            .onChange(of: saved) { value in
                ActivityLog.shared.record(value ? "Code storage acknowledged." : "Code storage acknowledgement removed.")
            }
            .onDisappear {
                if !completed { ActivityLog.shared.record("Registration dismissed without saving.") }
            }
            .task {
                guard step == .name, let draft = RegistrationDraft.pending(for: restrictions.sticker) else { return }
                name = draft.name
                first = draft.identity
                code = draft.code
                generatedAt = draft.generatedAt ?? Date()
                step = .recovery
            }
            .navigationTitle(restrictions.sticker == nil ? "Register sticker" : "Replace sticker")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") {
                        if step == .recovery { confirmDiscard = true } else { dismiss() }
                    }.disabled(scanner.active)
                }
            }
            .confirmationDialog("Discard this registration?", isPresented: $confirmDiscard) {
                Button("Discard registration", role: .destructive) {
                    do {
                        try RegistrationDraft.discard()
                        dismiss()
                    } catch {
                        discardFailed = true
                    }
                }
            } message: {
                Text("This recovery code will no longer work for this registration.")
            }
            .alert("Sticker saved", isPresented: $askToTest) {
                Button("Yes, test recovery") {
                    restrictions.startRecoveryGuide(code: code)
                    dismiss()
                }
                Button("No, go to home", role: .cancel) { dismiss() }
            } message: {
                Text("Would you like to test your recovery code now?")
            }
            .alert("Couldn’t discard registration", isPresented: $discardFailed) {
                Button("OK", role: .cancel) {}
            }
        }
    }

    private var scanStep: some View {
        let confirming = step == .confirm
        return Group {
            VStack(alignment: .leading, spacing: 12) {
                if confirming {
                    ScanSuccessCheckmark()
                        .frame(maxWidth: .infinity)
                        .padding(.bottom, 8)
                }
                Text(confirming
                     ? "First scan complete. Move your phone away, then scan the same sticker to confirm."
                     : "Hold the top of your iPhone near \(label). Keep the sticker backing on.")
                    .foregroundStyle(.secondary)
                    .lineSpacing(4)
                if !scanner.message.isEmpty {
                    Label(scanner.message, systemImage: "exclamationmark.circle")
                }
            }
            action(confirming ? "Confirm with second scan" : "Scan sticker",
                   icon: "wave.3.right", disabled: scanner.active, perform: scan)
        }
    }

    private var recoveryStep: some View {
        Group {
            VStack(alignment: .leading, spacing: 16) {
                Label("Sticker confirmed", systemImage: "checkmark.circle")
                    .font(.subheadline.weight(.semibold))
                if phase == .active {
                    Text(code).font(.title3.monospaced().bold()).privacySensitive()
                    CopyRecoveryCode(code: code)
                    ShareLink(item: recoveryMessage) {
                        Label("Share recovery code", systemImage: "square.and.arrow.up")
                    }
                } else {
                    Text("••••-••••-••••").font(.title3.monospaced().bold())
                }
                Text("Save the code somewhere you can access while locked. You can switch apps and come back to this step.")
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(16)
            .background(Color(uiColor: .secondarySystemGroupedBackground),
                        in: RoundedRectangle(cornerRadius: 16))
            Toggle("I saved my recovery code", isOn: $saved)
            action("Save sticker", icon: "checkmark", disabled: !saved || !restrictions.canEdit, perform: save)
            if failure { Text("Couldn’t save the sticker. Check that thip is unlocked and try again.") }
        }
    }

    private func action(_ title: String, icon: String, disabled: Bool, perform: @escaping () -> Void) -> some View {
        Button(action: perform) {
            Label(title, systemImage: icon)
        }
        .buttonStyle(RegistrationActionStyle())
        .disabled(disabled)
    }

    private func continueToScan() {
        guard !label.isEmpty else { return }
        step = .scan
    }

    private func scan() {
        let confirming = step == .confirm
        ActivityLog.shared.record(confirming ? "Confirmation scan requested." : "First registration scan requested.")
        scanner.read(confirming ? "Scan the same sticker again." : "Hold the top of your iPhone near the sticker.",
                     success: confirming ? "Sticker confirmed. Save your recovery code next." : "First scan complete. Move away and scan again.") { identity in
            if confirming {
                guard first == identity else {
                    ActivityLog.shared.record("Confirmation failed. Stickers differed.")
                    first = nil
                    step = .scan
                    return "Different sticker. Start again with the sticker you want to register."
                }
                let draft = RegistrationDraft(name: label, identity: identity, code: Sticker.generateCode())
                do {
                    try draft.write()
                } catch {
                    return "Couldn’t save your progress. Try the second scan again."
                }
                ActivityLog.shared.record("Sticker confirmed. Recovery code generated.")
                code = draft.code
                generatedAt = draft.generatedAt ?? Date()
                step = .recovery
            } else {
                ActivityLog.shared.record("First sticker read. Awaiting confirmation.")
                first = identity
                step = .confirm
            }
            return nil
        }
    }

    private func save() {
        guard saved, let first, !code.isEmpty else { return }
        if restrictions.register(Sticker(name: label, identity: first, code: code)) {
            try? RegistrationDraft.discard()
            completed = true
            askToTest = true
        } else {
            failure = true
        }
    }
}

private struct ScanSuccessCheckmark: View {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var showCheckmark = false

    var body: some View {
        ZStack {
            Circle().fill(Color.accentColor.opacity(0.13))
            Image(systemName: "checkmark")
                .font(.system(size: 32, weight: .semibold, design: .rounded))
                .foregroundStyle(Color.accentColor)
        }
        .frame(width: 80, height: 80)
        .scaleEffect(reduceMotion || showCheckmark ? 1 : 0.62)
        .opacity(reduceMotion || showCheckmark ? 1 : 0)
        .accessibilityHidden(true)
        .task {
            guard !reduceMotion else { return }
            // Give the system NFC sheet time to dismiss before animating.
            do {
                try await Task.sleep(for: .milliseconds(450))
            } catch {
                return
            }
            withAnimation(.spring(response: 0.38, dampingFraction: 0.56)) {
                showCheckmark = true
            }
        }
    }
}

private struct RegistrationActionStyle: ButtonStyle {
    @Environment(\.isEnabled) private var enabled

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.headline)
            .multilineTextAlignment(.center)
            .padding(.horizontal, 16)
            .padding(.vertical, 12)
            .frame(maxWidth: .infinity, minHeight: 54)
            .foregroundStyle(enabled ? Color.white : Color.secondary)
            .background(enabled ? Color.accentColor : Color.clear, in: Capsule())
            .overlay {
                Capsule().strokeBorder(enabled ? Color.clear : Color.secondary.opacity(0.5))
            }
            .contentShape(Capsule())
            .opacity(configuration.isPressed ? 0.8 : 1)
    }
}

struct CopyRecoveryCode: View {
    let code: String
    @State private var copied = false

    var body: some View {
        Button {
            UIPasteboard.general.setItems(
                [[UTType.plainText.identifier: code]],
                options: [.localOnly: true, .expirationDate: Date.now.addingTimeInterval(300)]
            )
            copied = true
            UIAccessibility.post(notification: .announcement, argument: "Recovery code copied")
        } label: {
            Label(copied ? "Copied · copy again" : "Copy recovery code",
                  systemImage: copied ? "checkmark" : "doc.on.doc")
        }
    }
}
