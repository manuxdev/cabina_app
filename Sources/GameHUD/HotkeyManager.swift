//
//  HotkeyManager.swift
//  Atajo global configurable para togglear el overlay (Carbon RegisterEventHotKey).
//

import AppKit
import Carbon.HIToolbox

final class HotkeyManager {
    private var hotKeyRef: EventHotKeyRef?
    private var eventHandler: EventHandlerRef?

    // Guardamos el callback de forma estática para alcanzarlo desde el handler C.
    private static var handlers: [UInt32: () -> Void] = [:]
    private static var nextID: UInt32 = 1

    private let id: UInt32
    private var keyCode: Int
    private var modifiers: Int

    init(keyCode: Int, modifiers: Int, callback: @escaping () -> Void) {
        self.keyCode = keyCode
        self.modifiers = modifiers
        self.id = HotkeyManager.nextID
        HotkeyManager.nextID += 1
        HotkeyManager.handlers[id] = callback
        installHandler()
        register()
    }

    /// Re-registra el atajo con una nueva combinación.
    func update(keyCode: Int, modifiers: Int) {
        self.keyCode = keyCode
        self.modifiers = modifiers
        if let hotKeyRef { UnregisterEventHotKey(hotKeyRef); self.hotKeyRef = nil }
        register()
    }

    private func installHandler() {
        var eventType = EventTypeSpec(eventClass: OSType(kEventClassKeyboard),
                                      eventKind: UInt32(kEventHotKeyPressed))
        InstallEventHandler(GetApplicationEventTarget(), { _, event, _ -> OSStatus in
            var hkID = EventHotKeyID()
            GetEventParameter(event, EventParamName(kEventParamDirectObject),
                              EventParamType(typeEventHotKeyID), nil,
                              MemoryLayout<EventHotKeyID>.size, nil, &hkID)
            HotkeyManager.handlers[hkID.id]?()
            return noErr
        }, 1, &eventType, nil, &eventHandler)
    }

    private func register() {
        let hotKeyID = EventHotKeyID(signature: OSType(0x47484B59 /* "GHKY" */), id: id)
        RegisterEventHotKey(UInt32(keyCode),
                            UInt32(modifiers),
                            hotKeyID,
                            GetApplicationEventTarget(),
                            0,
                            &hotKeyRef)
    }

    deinit {
        if let hotKeyRef { UnregisterEventHotKey(hotKeyRef) }
        if let eventHandler { RemoveEventHandler(eventHandler) }
        HotkeyManager.handlers[id] = nil
    }
}
