//
//  MetalHUD.swift
//  Control del Metal Performance HUD de Apple y de su volcado por frame.
//
//  Hay DOS cosas distintas, y confundirlas fue el fallo original:
//
//   1. Mostrar el HUD en pantalla → `defaults write -g MetalForceHudEnabled`.
//      Es global y persistente.
//   2. Volcar las estadísticas por frame al system log → variable de ENTORNO
//      `MTL_HUD_LOGGING_ENABLED=1` (el tech talk 110339 de Apple) — la doc de
//      "Customizing the Metal Performance HUD" la llama `MTL_HUD_LOG_ENABLED`,
//      así que ponemos las dos por si acaso.
//
//  Del punto 2 hay DOS vías y se usan las dos, porque ninguna cubre todos los
//  casos: la clave de `defaults` `MetalHudLoggingEnabled` (global, y la única que
//  llega a los juegos bajo CrossOver) y las variables de entorno, que se inyectan
//  al lanzar el juego o a nivel de sesión con `launchctl setenv`. En ambos casos
//  solo afecta a lo que arranque DESPUÉS.
//
//  El código anterior escribía `MetalForceHudLogging`, una clave que no existe en
//  ningún binario de macOS: por eso nunca llegó un solo frame.
//

import Foundation

enum MetalHUD {
    // MARK: - HUD visual (global, persistente)

    static func isEnabled() -> Bool {
        UserDefaults.standard.bool(forKey: "MetalForceHudEnabled")
    }

    static func setEnabled(_ on: Bool) {
        run("/usr/bin/defaults", ["write", "-g", "MetalForceHudEnabled", "-bool", on ? "YES" : "NO"])
    }

    // MARK: - Volcado por frame (clave de defaults)

    /// La clave REAL del volcado por frame. Se obtuvo capturando la consulta que
    /// hace el propio runtime de Metal al arrancar una app:
    ///
    ///   com.apple.defaults · "found no value for key MetalHudLoggingEnabled
    ///   in CFPrefsSearchListSource (Domain: <bundle-id>)"
    ///
    /// El código anterior escribía `MetalForceHudLogging`, que no existe: por eso
    /// no llegó nunca un solo frame. Las demás claves que consulta el runtime son
    /// `MetalForceHudEnabled`, `MTL_HUD_CONFIG`, `MetalForceCaptureEnabled`,
    /// `UseMetalTelemetry` y `MetalPerformancePerFrameSignpostsEnabled` (esta
    /// última, signposts por frame, es una fuente alternativa aún sin explorar).
    static let loggingKey = "MetalHudLoggingEnabled"

    static func setLoggingEnabled(_ on: Bool) {
        run("/usr/bin/defaults", ["write", "-g", loggingKey, "-bool", on ? "YES" : "NO"])
    }

    // MARK: - Volcado por frame (entorno del proceso)

    /// Variables que hay que darle al juego para que vuelque cada frame al log.
    ///
    /// Ojo con CrossOver: el acceso directo `.app` (Menu Helper) SÍ hereda estas
    /// variables, pero lanza `winewrapper.exe` con un entorno saneado y allí ya no
    /// están. Comprobado sobre el proceso vivo. Para juegos bajo wine la vía que
    /// cuenta es la clave de defaults, no el entorno.
    static var launchEnvironment: [String: String] {
        [
            "MTL_HUD_ENABLED": "1",
            "MTL_HUD_LOGGING_ENABLED": "1",   // nombre del tech talk de Apple
            "MTL_HUD_LOG_ENABLED": "1"        // nombre de la documentación
        ]
    }

    /// Aplica (o quita) el volcado a todo lo que se lance a partir de ahora.
    /// Las apps ya abiertas no cambian: hay que reiniciarlas.
    ///
    /// Se envuelve en `launchctl asuser <uid>` (como hace MetalHUDmenu) para
    /// apuntar sin ambigüedad al dominio de la sesión gráfica del usuario.
    static func setGlobalLogging(_ on: Bool) {
        for key in launchEnvironment.keys {
            let args = on ? ["setenv", key, "1"] : ["unsetenv", key]
            run("/bin/launchctl", ["asuser", "\(getuid())", "/bin/launchctl"] + args)
        }
    }

    // MARK: - Aspecto del HUD de Apple
    //
    // El HUD se configura por variables de entorno de sesión (lo mismo que hace
    // MetalHUDmenu). Solo afecta a lo que se lance después.

    /// Métricas que puede enseñar el HUD de Apple, con su nombre para
    /// `MTL_HUD_ELEMENTS`. Tomadas de la doc "Customizing the Metal Performance HUD".
    enum Element: String, CaseIterable, Identifiable, Codable {
        case device, memory, fps, fpsgraph, frameinterval, frameintervalgraph
        case frameintervalhistogram, gputime, gputimeline, presentdelay
        case thermal, framenumber, shaders, metalcpu, rosetta
        case layersize, layerscale, disk

        var id: String { rawValue }

        var label: String {
            switch self {
            case .device: return "Dispositivo"
            case .memory: return "Memoria"
            case .fps: return "FPS"
            case .fpsgraph: return "Gráfica de FPS"
            case .frameinterval: return "Intervalo de frame"
            case .frameintervalgraph: return "Gráfica de intervalo"
            case .frameintervalhistogram: return "Histograma"
            case .gputime: return "Tiempo de GPU"
            case .gputimeline: return "Línea de GPU"
            case .presentdelay: return "Retardo de present"
            case .thermal: return "Estado térmico"
            case .framenumber: return "Nº de frame"
            case .shaders: return "Shaders"
            case .metalcpu: return "CPU de Metal"
            case .rosetta: return "Rosetta"
            case .layersize: return "Tamaño de capa"
            case .layerscale: return "Escala de capa"
            case .disk: return "Disco"
            }
        }
    }

    enum Alignment: String, CaseIterable, Identifiable, Codable {
        case topleft, topcenter, topright
        case centerleft, centered, centerright
        case bottomleft, bottomcenter, bottomright

        var id: String { rawValue }

        var label: String {
            switch self {
            case .topleft: return "Sup. izq."
            case .topcenter: return "Sup. centro"
            case .topright: return "Sup. der."
            case .centerleft: return "Izquierda"
            case .centered: return "Centro"
            case .centerright: return "Derecha"
            case .bottomleft: return "Inf. izq."
            case .bottomcenter: return "Inf. centro"
            case .bottomright: return "Inf. der."
            }
        }
    }

    /// Vuelca la configuración de aspecto al entorno de la sesión.
    static func applyAppearance(elements: [Element], opacity: Double,
                                scale: Double, alignment: Alignment) {
        let list = elements.isEmpty ? [Element.fps] : elements
        setSessionEnv("MTL_HUD_ELEMENTS", list.map(\.rawValue).joined(separator: ","))
        setSessionEnv("MTL_HUD_OPACITY", String(format: "%.3f", opacity))
        setSessionEnv("MTL_HUD_SCALE", String(format: "%.3f", scale))
        setSessionEnv("MTL_HUD_ALIGNMENT", alignment.rawValue)
    }

    private static func setSessionEnv(_ key: String, _ value: String) {
        run("/bin/launchctl", ["asuser", "\(getuid())", "/bin/launchctl",
                               "setenv", key, value])
    }

    // MARK: - Helpers

    private static func run(_ path: String, _ args: [String]) {
        let p = Process()
        p.executableURL = URL(fileURLWithPath: path)
        p.arguments = args
        try? p.run()
        p.waitUntilExit()
    }

}
