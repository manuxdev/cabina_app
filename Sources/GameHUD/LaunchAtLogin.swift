//
//  LaunchAtLogin.swift
//  Abrir GameHUD al iniciar sesión (ServiceManagement, macOS 13+).
//  Requiere que la app esté empaquetada (.app); con `swift run` no aplica.
//

import Foundation
import ServiceManagement

enum LaunchAtLogin {
    static var isEnabled: Bool {
        SMAppService.mainApp.status == .enabled
    }

    @discardableResult
    static func set(_ enabled: Bool) -> Bool {
        do {
            if enabled {
                if SMAppService.mainApp.status != .enabled {
                    try SMAppService.mainApp.register()
                }
            } else {
                try SMAppService.mainApp.unregister()
            }
            return true
        } catch {
            NSLog("LaunchAtLogin error: \(error.localizedDescription)")
            return false
        }
    }
}
