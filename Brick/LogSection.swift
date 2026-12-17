#if DEBUG
import SwiftUI
import UniformTypeIdentifiers

private struct LogReport: Transferable {
    let content: Data

    static var transferRepresentation: some TransferRepresentation {
        FileRepresentation(exportedContentType: .plainText) { report in
            let url = FileManager.default.temporaryDirectory.appendingPathComponent("tenp-log.txt")
            try report.content.write(to: url, options: [.atomic, .completeFileProtection])
            return SentTransferredFile(url)
        }
        .suggestedFileName("tenp-log.txt")
    }
}

struct LogSection: View {
    let version: String
    @ObservedObject private var log = ActivityLog.shared

    var body: some View {
        Section {
            ShareLink(item: LogReport(content: log.report(
                version: version, system: "iOS " + UIDevice.current.systemVersion
            )), preview: SharePreview("tenp-log.txt")) {
                Label("Export log", systemImage: "square.and.arrow.up")
            }
            if let warning = log.warning { Text(warning) }
            ForEach(log.entries.indices.reversed(), id: \.self) { index in
                Text(log.entries[index]).font(.footnote).monospacedDigit()
            }
        } header: {
            Text("Activity log · UTC")
        } footer: {
            Text("\(version)\nLast 500 events. No sticker names, IDs or recovery codes.")
        }
    }
}

#endif
