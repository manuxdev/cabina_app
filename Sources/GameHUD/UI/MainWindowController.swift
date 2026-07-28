//
//  MainWindowController.swift
//  Ventana principal: sin barra de título (el contenido llega hasta arriba) y con
//  material translúcido detrás, que es lo que da el aspecto del mockup.
//

import AppKit
import SwiftUI

final class MainWindowController: NSObject, NSWindowDelegate {
    private var window: NSWindow?
    private let model: AppModel

    init(model: AppModel) {
        self.model = model
        super.init()
    }

    func show(_ screen: Screen? = nil) {
        if window == nil { build() }
        if let screen { model.screen = screen }
        NSApp.setActivationPolicy(.regular)
        NSApp.activate(ignoringOtherApps: true)
        window?.makeKeyAndOrderFront(nil)
    }

    private func build() {
        let w = NSWindow(
            contentRect: NSRect(x: 0, y: 0, width: 1190, height: 800),
            styleMask: [.titled, .closable, .miniaturizable, .resizable, .fullSizeContentView],
            backing: .buffered, defer: false
        )
        w.title = AppInfo.name
        w.titleVisibility = .hidden
        w.titlebarAppearsTransparent = true
        // La ventana se arrastra solo por la zona del titular. Con el fondo
        // arrastrable, editar la curva movería la ventana entera.
        w.isMovableByWindowBackground = false
        w.isReleasedWhenClosed = false
        w.minSize = NSSize(width: 960, height: 620)
        w.delegate = self
        w.setFrameAutosaveName("GameHUD.main")

        // Material del sistema por debajo: el color de marca va encima, en SwiftUI.
        let effect = NSVisualEffectView()
        effect.material = .underWindowBackground
        effect.blendingMode = .behindWindow
        effect.state = .active

        let hosting = NSHostingView(rootView: RootView(model: model))
        // Sin esto, el tamaño ideal de SwiftUI se convierte en una restricción y
        // AGRANDA la ventana: al entrar en pantallas con mucho contenido (el
        // Panel) la ventana se estiraba sola. Aquí manda la ventana; cada
        // pantalla se ocupa de caber o de tener scroll.
        hosting.sizingOptions = []
        hosting.translatesAutoresizingMaskIntoConstraints = false
        effect.addSubview(hosting)
        NSLayoutConstraint.activate([
            hosting.topAnchor.constraint(equalTo: effect.topAnchor),
            hosting.bottomAnchor.constraint(equalTo: effect.bottomAnchor),
            hosting.leadingAnchor.constraint(equalTo: effect.leadingAnchor),
            hosting.trailingAnchor.constraint(equalTo: effect.trailingAnchor)
        ])

        w.contentView = effect
        w.center()
        window = w
    }

    /// Al cerrar la ventana la app sigue viva en la barra de menú (es un HUD).
    func windowWillClose(_ notification: Notification) {
        if AppSettings.shared.menuBarEnabled {
            NSApp.setActivationPolicy(.accessory)
        }
    }
}
