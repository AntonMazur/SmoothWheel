import Foundation

struct ReleaseCheck {
    static var installed: String {
        Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "Development build"
    }

    let installedVersion: String
    let version: String
    let isNewer: Bool
    let notes: String
    let releaseURL: URL

    private struct Release: Decodable {
        let tag_name: String
        let body: String?
        let draft: Bool
        let prerelease: Bool
    }

    private static func components(_ value: String) throws -> [Int] {
        let parts = value.split(separator: ".", omittingEmptySubsequences: false)
        guard parts.count == 3 else { throw URLError(.cannotParseResponse) }
        return try parts.map { part in
            guard let number = Int(part), String(number) == part, number >= 0 else {
                throw URLError(.cannotParseResponse)
            }
            return number
        }
    }

    init(data: Data, installed: String) throws {
        let release = try JSONDecoder().decode(Release.self, from: data)
        guard !release.draft, !release.prerelease, release.tag_name.hasPrefix("v") else {
            throw URLError(.cannotParseResponse)
        }
        installedVersion = installed
        version = String(release.tag_name.dropFirst())
        isNewer = try Self.components(installed).lexicographicallyPrecedes(Self.components(version))
        notes = release.body?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        // Only a validated numeric tag can be appended to this project's release URL.
        releaseURL = URL(string: "https://github.com/AntonMazur/SmoothWheel/releases/tag/")!
            .appendingPathComponent(release.tag_name)
    }
}
