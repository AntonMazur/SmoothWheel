import Foundation
import ScrollCore

enum AppScrollChoice: Codable, Equatable {
    case global, native, builtIn(ScrollPreset), saved(UUID)

    func configuration(in presets: [SavedScrollPreset], reversed: Bool) -> ScrollConfiguration? {
        switch self {
        case .global, .native: return nil
        case .builtIn(let preset):
            return ScrollConfiguration(speed: preset.speed, smoothing: preset.smoothing, reversed: reversed)
        case .saved(let id): return presets.first { $0.id == id }?.configuration
        }
    }
}

enum AppAssignmentError: LocalizedError {
    case unreadable, invalidApp, stale
    var errorDescription: String? {
        switch self {
        case .unreadable: return "Per-app presets can’t be read. Your original settings have been preserved."
        case .invalidApp: return "Choose an application with a bundle identifier."
        case .stale: return "This selection has changed. Choose the app or preset again."
        }
    }
}

/// Only preset references are stored here. Native scrolling keeps using the legacy exclusion key.
final class AppPresetAssignments {
    static let key = "appPresetAssignments"
    private struct Collection: Codable {
        var schemaVersion = 1
        var assignments: [String: AppScrollChoice]
    }
    private let defaults: UserDefaults
    private(set) var references: [String: AppScrollChoice] = [:]
    private(set) var unreadable = false

    init(defaults: UserDefaults) {
        self.defaults = defaults
        guard defaults.object(forKey: Self.key) != nil else { return }
        guard let data = defaults.data(forKey: Self.key),
              let collection = try? JSONDecoder().decode(Collection.self, from: data),
              collection.schemaVersion == 1,
              collection.assignments.allSatisfy({ Self.validID($0.key) && $0.value != .global && $0.value != .native }) else {
            unreadable = true
            return
        }
        references = collection.assignments
    }

    static func validID(_ id: String) -> Bool {
        !id.isEmpty && id.rangeOfCharacter(from: .whitespacesAndNewlines) == nil
    }

    func set(_ choice: AppScrollChoice, for id: String) throws {
        guard Self.validID(id) else { throw AppAssignmentError.invalidApp }
        var next = references
        next[id] = choice == .global || choice == .native ? nil : choice
        try commit(next)
    }

    func removeReferences(to id: UUID) throws {
        guard references.values.contains(.saved(id)) else { return }
        try commit(references.filter { $0.value != .saved(id) })
    }

    private func commit(_ next: [String: AppScrollChoice]) throws {
        guard !unreadable else { throw AppAssignmentError.unreadable }
        guard next != references else { return }
        let data = try JSONEncoder().encode(Collection(assignments: next))
        defaults.set(data, forKey: Self.key)
        references = next
    }
}
