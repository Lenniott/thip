import CryptoKit
import Foundation

struct Sticker: Codable, Equatable {
    let name: String
    private let identity: Data
    private let recovery: Data
    var setupComplete = false
    let numeric: Bool?

    enum CodingKeys: String, CodingKey {
        case name, identity, recovery, numeric
        case setupComplete = "tested" // Preserve existing stickers.
    }

    init(name: String, identity: Data, code: String) {
        self.name = name
        self.identity = identity
        recovery = Self.digest(code)
        numeric = code.allSatisfy(\.isNumber)
    }

    static func generateCode() -> String {
        String(Int64.random(in: 1_000_000_000...9_999_999_999))
    }

    private static func digest(_ code: String) -> Data {
        let normalized = code.uppercased().filter { !$0.isWhitespace && $0 != "-" }
        return Data(SHA256.hash(data: Data(normalized.utf8)))
    }

    func accepts(code: String) -> Bool {
        let lines = code.split(whereSeparator: \.isNewline)
        let heading = lines.first?.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        if heading == "thip recovery code" || heading == "te•on•p recovery code" || heading == "tenp recovery code" {
            let codeLines = lines.compactMap { line -> Substring? in
                guard line.lowercased().hasPrefix("code:") else { return nil }
                return line.dropFirst("code:".count)
            }
            guard codeLines.count == 1, let value = codeLines.first else { return false }
            return Self.digest(String(value)) == recovery
        }
        return Self.digest(code) == recovery
    }
    func matches(_ scan: Data) -> Bool { scan == identity }

    static func fingerprint(family: String, id: Data) -> Data? {
        guard !id.isEmpty else { return nil }
        return Data(SHA256.hash(data: Data(family.utf8) + id))
    }
}
