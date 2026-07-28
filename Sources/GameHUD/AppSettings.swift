//
//  AppSettings.swift
//  Ajustes de la GUI persistidos en UserDefaults. ObservableObject para que el
//  HUD (SwiftUI) reaccione a la visibilidad de métricas en vivo.
//

import Foundation
import Combine
import Carbon.HIToolbox

/// Widget del overlay. El orden de este enum es el orden en que se pintan.
enum HUDWidget: String, CaseIterable, Identifiable, Codable {
    // El orden manda cómo se pintan en el overlay; la gráfica va al final.
    case fps, frametime, gpu, cpu, temp, ram, watts, fan, chart
    var id: String { rawValue }

    var label: String {
        switch self {
        case .fps: return "FPS"
        case .frametime: return "Frametime"
        case .gpu: return "GPU %"
        case .cpu: return "CPU %"
        case .temp: return "Temperatura"
        case .ram: return "Memoria del juego"
        case .watts: return "Consumo"
        case .fan: return "Ventilador"
        case .chart: return "Gráfica de FPS"
        }
    }

    var short: String {
        switch self {
        case .fps: return "FPS"
        case .frametime: return "FT"
        case .gpu: return "GPU"
        case .cpu: return "CPU"
        case .temp: return "TMP"
        case .ram: return "MEM"
        case .watts: return "W"
        case .fan: return "FAN"
        case .chart: return "GRÁF"
        }
    }

    /// La gráfica solo tiene sentido en el overlay: en la barra de menú no cabe.
    static var menuBarCases: [HUDWidget] { allCases.filter { $0 != .chart } }
}

enum HUDOrientation: String, Codable { case horizontal, vertical }
/// Qué acompaña a la cifra en el overlay.
enum HUDLabelMode: String, Codable { case both, label, value }

final class AppSettings: ObservableObject {
    static let shared = AppSettings()
    private let d = UserDefaults.standard

    @Published var hotKeyCode: Int        { didSet { d.set(hotKeyCode, forKey: "hk.code") } }
    @Published var hotKeyModifiers: Int   { didSet { d.set(hotKeyModifiers, forKey: "hk.mod") } }
    /// Atajo global para empezar/parar una captura sin salir del juego.
    @Published var recHotKeyCode: Int      { didSet { d.set(recHotKeyCode, forKey: "hk.rec.code") } }
    @Published var recHotKeyModifiers: Int { didSet { d.set(recHotKeyModifiers, forKey: "hk.rec.mod") } }
    @Published var refreshInterval: Double { didSet { d.set(refreshInterval, forKey: "refresh") } }

    // Widgets visibles en el overlay
    @Published var hudWidgets: Set<HUDWidget> {
        didSet { d.set(hudWidgets.map(\.rawValue), forKey: "hud.widgets") }
    }

    // Apariencia del overlay
    @Published var hudOrientation: HUDOrientation { didSet { d.set(hudOrientation.rawValue, forKey: "hud.orient") } }
    @Published var hudLabelMode: HUDLabelMode     { didSet { d.set(hudLabelMode.rawValue, forKey: "hud.labels") } }
    @Published var hudOpacity: Double             { didSet { d.set(hudOpacity, forKey: "hud.opacity") } }
    @Published var hudScale: Double               { didSet { d.set(hudScale, forKey: "hud.scale") } }
    @Published var hudCompact: Bool               { didSet { d.set(hudCompact, forKey: "hud.compact") } }
    @Published var hudSparkline: Bool             { didSet { d.set(hudSparkline, forKey: "hud.spark") } }

    /// El overlay solo se muestra mientras hay un juego en marcha. Es el
    /// comportamiento esperable de un HUD de juego: fuera del juego, estorba.
    @Published var overlayOnlyInGame: Bool { didSet { d.set(overlayOnlyInGame, forKey: "overlay.ingame") } }
    @Published var gameBundleIDs: [String] { didSet { d.set(gameBundleIDs, forKey: "games") } }

    // Barra de menú
    @Published var menuBarEnabled: Bool { didSet { d.set(menuBarEnabled, forKey: "bar.on") } }
    /// Métricas del título de la barra de menú (el FPS sustituye al resto en juego).
    @Published var menuBarWidgets: Set<HUDWidget> {
        didSet { d.set(menuBarWidgets.map(\.rawValue), forKey: "bar.widgets") }
    }

    func toggleMenuBar(_ w: HUDWidget) {
        if menuBarWidgets.contains(w) { menuBarWidgets.remove(w) } else { menuBarWidgets.insert(w) }
    }

    // Benchmark
    @Published var benchDuration: Double { didSet { d.set(benchDuration, forKey: "bench.dur") } }
    @Published var benchWarmup: Double   { didSet { d.set(benchWarmup, forKey: "bench.warm") } }
    @Published var benchAutoCSV: Bool    { didSet { d.set(benchAutoCSV, forKey: "bench.csv") } }

    // Aspecto del Metal HUD de Apple (variables de sesión)
    @Published var metalElements: [MetalHUD.Element] {
        didSet { d.set(metalElements.map(\.rawValue), forKey: "mtl.elements"); applyMetalAppearance() }
    }
    @Published var metalOpacity: Double  { didSet { d.set(metalOpacity, forKey: "mtl.opacity"); applyMetalAppearance() } }
    @Published var metalScale: Double    { didSet { d.set(metalScale, forKey: "mtl.scale"); applyMetalAppearance() } }
    @Published var metalAlignment: MetalHUD.Alignment {
        didSet { d.set(metalAlignment.rawValue, forKey: "mtl.align"); applyMetalAppearance() }
    }

    func applyMetalAppearance() {
        MetalHUD.applyAppearance(elements: metalElements, opacity: metalOpacity,
                                 scale: metalScale, alignment: metalAlignment)
    }

    func toggleMetalElement(_ e: MetalHUD.Element) {
        if let i = metalElements.firstIndex(of: e) { metalElements.remove(at: i) }
        else { metalElements.append(e) }
    }

    // Alertas
    @Published var memAlertGB: Double    { didSet { d.set(memAlertGB, forKey: "alert.mem") } }
    @Published var tempAlertC: Double    { didSet { d.set(tempAlertC, forKey: "alert.temp") } }
    @Published var warnThrottling: Bool  { didSet { d.set(warnThrottling, forKey: "alert.throttle") } }

    // MARK: Compatibilidad con el código antiguo del overlay

    var showCPU: Bool { hudWidgets.contains(.cpu) }
    var showGPU: Bool { hudWidgets.contains(.gpu) }
    var showCPUTemp: Bool { hudWidgets.contains(.temp) }
    var showGPUTemp: Bool { hudWidgets.contains(.temp) }
    var showRAM: Bool { hudWidgets.contains(.ram) }
    var showFan: Bool { hudWidgets.contains(.fan) }
    var showWatt: Bool { hudWidgets.contains(.watts) }

    func toggle(_ w: HUDWidget) {
        if hudWidgets.contains(w) { hudWidgets.remove(w) } else { hudWidgets.insert(w) }
    }

    private init() {
        hotKeyCode = d.object(forKey: "hk.code") as? Int ?? Int(kVK_ANSI_H)
        hotKeyModifiers = d.object(forKey: "hk.mod") as? Int ?? (optionKey | cmdKey)
        recHotKeyCode = d.object(forKey: "hk.rec.code") as? Int ?? Int(kVK_ANSI_R)
        recHotKeyModifiers = d.object(forKey: "hk.rec.mod") as? Int ?? (optionKey | cmdKey)
        // Medio segundo: el HUD se siente vivo sin castigar al SMC.
        refreshInterval = d.object(forKey: "refresh") as? Double ?? 0.5

        if var raw = d.stringArray(forKey: "hud.widgets") {
            // La gráfica pasó de ser un interruptor suelto a un widget más:
            // se traslada una sola vez lo que el usuario ya tenía elegido.
            if !d.bool(forKey: "hud.widgets.chartMigrated") {
                if d.object(forKey: "hud.spark") as? Bool ?? true {
                    raw.append(HUDWidget.chart.rawValue)
                }
                d.set(true, forKey: "hud.widgets.chartMigrated")
            }
            hudWidgets = Set(raw.compactMap(HUDWidget.init(rawValue:)))
        } else {
            // Migración desde los interruptores sueltos de la versión anterior.
            var set: Set<HUDWidget> = [.fps, .frametime, .gpu, .cpu, .temp, .watts]
            if d.object(forKey: "m.cpu") != nil {
                set = []
                if d.bool(forKey: "m.cpu") { set.insert(.cpu) }
                if d.bool(forKey: "m.gpu") { set.insert(.gpu) }
                if d.bool(forKey: "m.tcpu") || d.bool(forKey: "m.tgpu") { set.insert(.temp) }
                if d.bool(forKey: "m.ram") { set.insert(.ram) }
                if d.bool(forKey: "m.fan") { set.insert(.fan) }
                if d.bool(forKey: "m.watt") { set.insert(.watts) }
                set.formUnion([.fps, .frametime])
            }
            hudWidgets = set
        }

        hudOrientation = HUDOrientation(rawValue: d.string(forKey: "hud.orient") ?? "") ?? .vertical
        hudLabelMode = HUDLabelMode(rawValue: d.string(forKey: "hud.labels") ?? "") ?? .both
        hudOpacity = d.object(forKey: "hud.opacity") as? Double ?? 82
        hudScale = d.object(forKey: "hud.scale") as? Double ?? 100
        hudCompact = d.object(forKey: "hud.compact") as? Bool ?? false
        hudSparkline = d.object(forKey: "hud.spark") as? Bool ?? true

        overlayOnlyInGame = d.object(forKey: "overlay.ingame") as? Bool ?? true
        gameBundleIDs = d.stringArray(forKey: "games") ?? []
        menuBarEnabled = d.object(forKey: "bar.on") as? Bool ?? true
        if let raw = d.stringArray(forKey: "bar.widgets") {
            menuBarWidgets = Set(raw.compactMap(HUDWidget.init(rawValue:)))
        } else {
            menuBarWidgets = [.fps, .cpu, .temp, .watts, .ram]
        }

        benchDuration = d.object(forKey: "bench.dur") as? Double ?? 60
        benchWarmup = d.object(forKey: "bench.warm") as? Double ?? 3
        benchAutoCSV = d.object(forKey: "bench.csv") as? Bool ?? false

        if let raw = d.stringArray(forKey: "mtl.elements") {
            metalElements = raw.compactMap(MetalHUD.Element.init(rawValue:))
        } else {
            metalElements = [.fps, .frameinterval, .frameintervalgraph, .gputime, .memory]
        }
        metalOpacity = d.object(forKey: "mtl.opacity") as? Double ?? 1.0
        metalScale = d.object(forKey: "mtl.scale") as? Double ?? 0.20
        metalAlignment = MetalHUD.Alignment(rawValue: d.string(forKey: "mtl.align") ?? "") ?? .topright

        memAlertGB = d.object(forKey: "alert.mem") as? Double ?? 12
        tempAlertC = d.object(forKey: "alert.temp") as? Double ?? 92
        warnThrottling = d.object(forKey: "alert.throttle") as? Bool ?? true
    }
}
