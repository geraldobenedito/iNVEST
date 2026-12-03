import Foundation
import InvestCore

actor WealthHistoryStore {
    struct Result: Sendable {
        let points: [ValuationSnapshot]
        var storageIssue = false
    }

    private var cache: (file: URL, points: [ValuationSnapshot])?

    func record(_ wealth: WealthSummary, at date: Date, file: URL) -> Result {
        var points: [ValuationSnapshot]
        do {
            if let cache, cache.file == file {
                points = cache.points
            } else if FileManager.default.fileExists(atPath: file.path) {
                points = try JSONDecoder().decode([ValuationSnapshot].self, from: Data(contentsOf: file))
            } else {
                points = []
            }
        } catch {
            var current: [ValuationSnapshot] = []
            _ = PortfolioTimeline.recordNetWorth(wealth, at: date, in: &current)
            return .init(points: current, storageIssue: true)
        }
        guard !Task.isCancelled else { return .init(points: points) }
        if PortfolioTimeline.recordNetWorth(wealth, at: date, in: &points) {
            do {
                var directory = file.deletingLastPathComponent()
                try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true,
                                                        attributes: [.protectionKey: FileProtectionType.completeUntilFirstUserAuthentication])
                var values = URLResourceValues()
                values.isExcludedFromBackup = true
                try directory.setResourceValues(values)
                try JSONEncoder().encode(points).write(to: file, options: [.atomic, .completeFileProtectionUntilFirstUserAuthentication])
            } catch {
                cache = nil
                return .init(points: points, storageIssue: true)
            }
        }
        cache = (file, points)
        return .init(points: points)
    }
}
