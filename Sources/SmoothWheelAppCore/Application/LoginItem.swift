import ServiceManagement

struct LoginItem {
    var status: () -> SMAppService.Status = { SMAppService.mainApp.status }
    var register: () throws -> Void = { try SMAppService.mainApp.register() }
    var unregister: () throws -> Void = { try SMAppService.mainApp.unregister() }
    var openSettings: () -> Void = { SMAppService.openSystemSettingsLoginItems() }

    func toggle() throws {
        switch status() {
        case .enabled:
            try unregister()
        case .requiresApproval:
            openSettings()
        case .notRegistered, .notFound:
            try register()
            if status() == .requiresApproval { openSettings() }
        @unknown default:
            openSettings()
        }
    }
}
