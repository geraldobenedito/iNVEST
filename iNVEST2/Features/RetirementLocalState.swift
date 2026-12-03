import Foundation
import InvestCore

/// This compact file is keyed by workspace and independent of the ledger and older scenario files.
struct RetirementLocalState: Codable {
    var settings = RetirementSettings()
    var simulation: IncomeSimulation?

    static func load(_ file: URL?) throws -> Self {
        guard let file, FileManager.default.fileExists(atPath: file.path) else { return .init() }
        return try JSONDecoder().decode(Self.self, from: Data(contentsOf: file))
    }

    func save(_ file: URL) throws {
        var directory = file.deletingLastPathComponent()
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true,
                                               attributes: [.protectionKey: FileProtectionType.completeUntilFirstUserAuthentication])
        var values = URLResourceValues()
        values.isExcludedFromBackup = true
        try directory.setResourceValues(values)
        try JSONEncoder().encode(self).write(to: file, options: [.atomic, .completeFileProtectionUntilFirstUserAuthentication])
    }
}
