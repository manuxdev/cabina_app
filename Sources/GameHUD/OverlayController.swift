//
//  OverlayController.swift
//  Ventana flotante borderless, always-on-top, arrastrable.
//

import AppKit
import SwiftUI

final class OverlayController {
    private let panel: NSPanel
    private let metrics: MetricsEngine
    private(set) var visible = true
    private let frameKey = "GameHUD.overlay.origin"
    /// Se avisa al cambiar la visibilidad para que la UI refleje el estado.
    var onVisibilityChange: ((Bool) -> Void)?

    init(metrics: MetricsEngine, fps: FPSEngine) {
        self.metrics = metrics

        // Como `contentViewController` (y NO como `contentView`): así AppKit
        // redimensiona la ventana al tamaño que pide SwiftUI y la mantiene al día.
        // Con `contentView` la ventana se quedaba fija en su tamaño inicial y
        // recortaba el HUD en cuanto crecía la escala o se añadían widgets.
        let hosting = NSHostingController(rootView: OverlayView(metrics: metrics, fps: fps))
        hosting.sizingOptions = [.preferredContentSize]

        // El styleMask se fija AL CREAR la ventana. Cambiarlo después a
        // `.borderless` invalidaba el dimensionado automático y el HUD salía
        // apretado en vez de crecer con la escala.
        panel = NSPanel(
            contentRect: NSRect(x: 0, y: 0, width: 200, height: 120),
            styleMask: [.borderless, .nonactivatingPanel],
            backing: .buffered,
            defer: false
        )
        panel.contentViewController = hosting
        panel.isFloatingPanel = true
        // Nivel muy alto para quedar por encima de juegos a pantalla completa.
        panel.level = NSWindow.Level(rawValue: Int(CGShieldingWindowLevel()) + 1)
        panel.backgroundColor = .clear
        panel.isOpaque = false
        panel.hasShadow = false          // el HUD va sin marco ni sombra
        panel.hidesOnDeactivate = false
        panel.isMovableByWindowBackground = true  // arrastre libre desde cualquier punto
        panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .stationary, .ignoresCycle]

        restorePosition()

        // Guardar la posición cuando el usuario lo arrastra.
        NotificationCenter.default.addObserver(
            self, selector: #selector(savePosition),
            name: NSWindow.didMoveNotification, object: panel
        )
    }

    // Mostrar/ocultar con transparencia, sin sacar la ventana de los Spaces.
    // Así, al entrar un juego a su propio Space de pantalla completa, la ventana
    // (canJoinAllSpaces) ya está presente y aparece encima sin re-ordenar.
    func show() {
        // Re-aplicar el comportamiento de Spaces fuerza al window server a colocar
        // la ventana en el Space activo (incl. el fullscreen nuevo de un juego).
        panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .stationary, .ignoresCycle]
        panel.alphaValue = 1
        panel.ignoresMouseEvents = false
        panel.orderFrontRegardless()
        visible = true
        onVisibilityChange?(true)
        // Re-afirmar tras la transición de Space (la animación tarda un instante).
        for delay in [0.3, 0.8] {
            DispatchQueue.main.asyncAfter(deadline: .now() + delay) { [weak self] in
                guard let self, self.visible else { return }
                self.panel.orderFrontRegardless()
            }
        }
    }

    func hide() {
        panel.alphaValue = 0
        panel.ignoresMouseEvents = true   // invisible y sin capturar clics
        visible = false
        onVisibilityChange?(false)
    }

    func toggle() {
        visible ? hide() : show()
    }

    // MARK: - Persistencia de posición

    private func restorePosition() {
        if let s = UserDefaults.standard.string(forKey: frameKey) {
            let p = NSPointFromString(s)
            panel.setFrameOrigin(p)
        } else if let screen = NSScreen.main {
            // por defecto: esquina superior izquierda con margen
            let f = screen.visibleFrame
            panel.setFrameOrigin(NSPoint(x: f.minX + 20,
                                         y: f.maxY - panel.frame.height - 20))
        }
    }

    @objc private func savePosition() {
        UserDefaults.standard.set(NSStringFromPoint(panel.frame.origin), forKey: frameKey)
    }
}
