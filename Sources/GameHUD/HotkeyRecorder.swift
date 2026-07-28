//
//  HotkeyRecorder.swift
//  Botón que captura una combinación de teclas + utilidades de formato.
//

import AppKit
import Carbon.HIToolbox

enum HotkeyFormat {
    /// Convierte NSEvent.ModifierFlags a la máscara de Carbon (cmdKey, optionKey…).
    static func carbonModifiers(from flags: NSEvent.ModifierFlags) -> Int {
        var m = 0
        if flags.contains(.command) { m |= cmdKey }
        if flags.contains(.option)  { m |= optionKey }
        if flags.contains(.control) { m |= controlKey }
        if flags.contains(.shift)   { m |= shiftKey }
        return m
    }

    static func string(code: Int, mods: Int) -> String {
        var s = ""
        if mods & controlKey != 0 { s += "⌃" }
        if mods & optionKey  != 0 { s += "⌥" }
        if mods & shiftKey   != 0 { s += "⇧" }
        if mods & cmdKey     != 0 { s += "⌘" }
        s += keyName(code)
        return s.isEmpty ? "—" : s
    }

    static func keyName(_ code: Int) -> String {
        let map: [Int: String] = [
            kVK_ANSI_A: "A", kVK_ANSI_B: "B", kVK_ANSI_C: "C", kVK_ANSI_D: "D",
            kVK_ANSI_E: "E", kVK_ANSI_F: "F", kVK_ANSI_G: "G", kVK_ANSI_H: "H",
            kVK_ANSI_I: "I", kVK_ANSI_J: "J", kVK_ANSI_K: "K", kVK_ANSI_L: "L",
            kVK_ANSI_M: "M", kVK_ANSI_N: "N", kVK_ANSI_O: "O", kVK_ANSI_P: "P",
            kVK_ANSI_Q: "Q", kVK_ANSI_R: "R", kVK_ANSI_S: "S", kVK_ANSI_T: "T",
            kVK_ANSI_U: "U", kVK_ANSI_V: "V", kVK_ANSI_W: "W", kVK_ANSI_X: "X",
            kVK_ANSI_Y: "Y", kVK_ANSI_Z: "Z",
            kVK_ANSI_0: "0", kVK_ANSI_1: "1", kVK_ANSI_2: "2", kVK_ANSI_3: "3",
            kVK_ANSI_4: "4", kVK_ANSI_5: "5", kVK_ANSI_6: "6", kVK_ANSI_7: "7",
            kVK_ANSI_8: "8", kVK_ANSI_9: "9",
            kVK_Space: "Espacio", kVK_Return: "↩", kVK_Tab: "⇥", kVK_Escape: "⎋",
            kVK_F1: "F1", kVK_F2: "F2", kVK_F3: "F3", kVK_F4: "F4", kVK_F5: "F5",
            kVK_F6: "F6", kVK_F7: "F7", kVK_F8: "F8", kVK_F9: "F9", kVK_F10: "F10",
            kVK_F11: "F11", kVK_F12: "F12"
        ]
        return map[code] ?? "key\(code)"
    }
}

final class HotkeyRecorderButton: NSButton {
    var onCapture: ((Int, Int) -> Void)?
    private var recording = false

    override init(frame: NSRect) {
        super.init(frame: frame)
        bezelStyle = .rounded
        setButtonType(.momentaryPushIn)
        target = self
        action = #selector(startRecording)
    }
    required init?(coder: NSCoder) { fatalError() }

    override var acceptsFirstResponder: Bool { true }

    func display(code: Int, mods: Int) {
        title = HotkeyFormat.string(code: code, mods: mods)
    }

    @objc private func startRecording() {
        recording = true
        title = "Pulsa una combinación…"
        window?.makeFirstResponder(self)
    }

    override func keyDown(with event: NSEvent) {
        guard recording else { super.keyDown(with: event); return }
        let mods = HotkeyFormat.carbonModifiers(from: event.modifierFlags)
        // Exigir al menos un modificador para no capturar teclas sueltas.
        guard mods != 0 else { return }
        recording = false
        let code = Int(event.keyCode)
        display(code: code, mods: mods)
        onCapture?(code, mods)
    }
}
