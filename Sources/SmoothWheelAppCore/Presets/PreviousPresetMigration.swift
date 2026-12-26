import Foundation
import ScrollCore

/// The exact built-in values before 0.5.1. Rounded labels cannot identify a saved pair.
extension PresetSelection {
    var previousBuiltIn: ScrollPreset? {
        guard loadIssue == nil, activeID == nil, builtIn == nil else { return nil }
        switch (configuration.speed, configuration.smoothing) {
        case (0.8, 0.15): return .precise
        case (1, 0.45): return .balanced
        case (1.2, 0.8): return .relaxed
        default: return nil
        }
    }
}

enum PreviousPresetNotice: Equatable, Codable {
    case saved(SavedScrollPreset, reused: Bool)
    case full(ScrollConfiguration)

    func matches(_ selection: PresetSelection) -> Bool {
        switch self {
        case .saved(let record, _):
            return selection.activeID == record.id && selection.configuration == record.configuration
                && selection.presets.contains(record)
        case .full(let configuration):
            return selection.previousBuiltIn != nil && selection.configuration == configuration
                && selection.presets.count == SavedPresetStore.capacity
        }
    }
}

/// Local, one-time decision. The intent precedes the collection write so a restart can
/// recognize the same record on either side of the save without picking another name.
final class PreviousPresetMigration {
    static let key = "previousPreset051"
    enum State: Codable, Equatable {
        case saving(SavedScrollPreset, reused: Bool)
        case pending(PreviousPresetNotice)
    }

    private let defaults: UserDefaults
    private(set) var pending: Result<PreviousPresetNotice, Error>?

    init(defaults: UserDefaults) { self.defaults = defaults }

    func load(selection: PresetSelection, store: SavedPresetStore) {
        pending = nil
        do {
            if let marker = defaults.object(forKey: Self.key) {
                guard let data = marker as? Data, let state = try? JSONDecoder().decode(State.self, from: data) else { return }
                guard hasStoredValues(selection.configuration) else { return finish() }
                switch state {
                case .pending(let notice):
                    guard notice.matches(selection) else { return finish() }
                    pending = .success(notice)
                case .saving(let record, let reused):
                    guard record.configuration == selection.configuration, selection.loadIssue == nil else { return finish() }
                    if store.activePreset != record {
                        guard let preset = selection.previousBuiltIn,
                              let candidate = store.previousCandidate(for: preset, configuration: selection.configuration),
                              candidate.record.name == record.name, candidate.reused == reused,
                              reused ? candidate.record == record : !store.presets.contains(where: { $0.id == record.id })
                        else { return finish() }
                        try store.activatePrevious(record, reused: reused)
                    }
                    try publish(.saved(record, reused: reused), store: store)
                }
                return
            }

            guard let preset = selection.previousBuiltIn, hasStoredValues(selection.configuration) else { return finish() }
            guard let candidate = store.previousCandidate(for: preset, configuration: selection.configuration) else {
                return try publish(.full(selection.configuration), store: store)
            }
            try write(.saving(candidate.record, reused: candidate.reused))
            try store.activatePrevious(candidate.record, reused: candidate.reused)
            try publish(.saved(candidate.record, reused: candidate.reused), store: store)
        } catch {
            finish()
            pending = .failure(error)
        }
    }

    private func hasStoredValues(_ configuration: ScrollConfiguration) -> Bool {
        // Ignore launch arguments and registered defaults in the app's domain.
        let domain = defaults === UserDefaults.standard ? Bundle.main.bundleIdentifier.map {
            defaults.persistentDomain(forName: $0) ?? [:]
        } : nil
        func value(_ key: String) -> Any? {
            if let domain { return domain[key] }
            return defaults.object(forKey: key)
        }
        func matches(_ key: String, _ expected: Double) -> Bool {
            guard let number = value(key) as? NSNumber, CFGetTypeID(number) != CFBooleanGetTypeID() else { return false }
            return number.doubleValue == expected
        }
        if let reversed = value("reversed") {
            guard let flag = reversed as? NSNumber, CFGetTypeID(flag) == CFBooleanGetTypeID(),
                  flag.boolValue == configuration.reversed else { return false }
        }
        return matches("speed", configuration.speed) && matches("smoothing", configuration.smoothing)
    }

    private func write(_ state: State) throws {
        let data = try JSONEncoder().encode(state)
        defaults.set(data, forKey: Self.key)
        guard defaults.data(forKey: Self.key) == data else { throw SavedPresetError.writeFailed }
    }

    private func publish(_ notice: PreviousPresetNotice, store: SavedPresetStore) throws {
        do {
            try write(.pending(notice))
        } catch {
            // The original intent can still recover this exact committed record on relaunch.
            guard case .saved(let record, let reused) = notice, store.activePreset == record,
                  let data = defaults.data(forKey: Self.key),
                  try JSONDecoder().decode(State.self, from: data) == .saving(record, reused: reused)
            else { throw error }
        }
        pending = .success(notice)
    }

    func invalidateIfNeeded(_ selection: PresetSelection) {
        if case .success(let notice) = pending, !notice.matches(selection) { finish() }
    }

    func finish() {
        pending = nil
        defaults.set(true, forKey: Self.key)
    }
}
