import Foundation
import Testing

@MainActor func presetEvidence(_ criterion: String, _ result: [String: Any]) throws {
    try FileManager.default.createDirectory(at: artifactsRoot, withIntermediateDirectories: true)
    let url = artifactsRoot.appendingPathComponent("saved-presets-results.json")
    var report: [String: Any] = [:]
    if let data = try? Data(contentsOf: url), let previous = try JSONSerialization.jsonObject(with: data) as? [String: Any] { report = previous }
    report[criterion] = result
    try JSONSerialization.data(withJSONObject: report, options: [.prettyPrinted, .sortedKeys]).write(to: url)
}

@MainActor func presetDefaults() throws -> (String, UserDefaults) {
    let suite = "local.smoothwheel.presets.tests.\(UUID().uuidString)"
    return (suite, try #require(UserDefaults(suiteName: suite)))
}
