//
//  gamehud-fand — daemon de control de ventilador (requiere root).
//
//  Lee la fórmula compartida (FanConfig), calcula el rpm objetivo según la
//  temperatura actual y lo aplica al SMC. Resetea el ventilador a automático al
//  salir (SIGINT/SIGTERM) o cuando el control se desactiva.
//
//  Uso:   sudo .build/debug/gamehud-fand
//  Parar: Ctrl-C  (o launchctl si se instala como LaunchDaemon)
//

import Foundation
import GameHUDCore

// Antes del chequeo de root: la app pregunta la versión sin privilegios para
// saber si la copia instalada se quedó atrás.
if CommandLine.arguments.contains("--version") {
    print(DaemonVersion.current)
    exit(0)
}

guard getuid() == 0 else {
    FileHandle.standardError.write(Data("gamehud-fand: requiere root. Ejecuta con sudo.\n".utf8))
    exit(1)
}

// Opcional: dir de config explícito (útil como LaunchDaemon, sin SUDO_USER).
//   gamehud-fand /Users/<tu_usuario>/Library/Application Support/GameHUD
let extraArgs = CommandLine.arguments.dropFirst()
if let dir = extraArgs.first, !dir.isEmpty {
    FanConfig.overrideDir = dir
}

let smc = SMC()
guard smc.open() else {
    FileHandle.standardError.write(Data("gamehud-fand: no se pudo abrir el SMC.\n".utf8))
    exit(1)
}

// Límites del ventilador (con fallback).
let limits = smc.fanLimits() ?? (min: 1000, max: 5000)
var controlling = false

// Anti-oscilación: suavizado de temperatura + banda muerta + re-aseguro periódico.
// Los parámetros se leen del archivo compartido (editables desde la GUI).
var smoothedTemp = 0.0      // media móvil exponencial (EMA) de la temperatura
var appliedTarget = -1.0    // último rpm efectivamente escrito
var sinceForce = 0

func applyAuto() {
    if controlling {
        _ = smc.resetFan(0)
        controlling = false
    }
}

func shutdown() {
    applyAuto()
    smc.close()
    FileHandle.standardError.write(Data("gamehud-fand: ventilador devuelto a automático. Saliendo.\n".utf8))
    exit(0)
}

// Reset garantizado ante señales y salida normal.
signal(SIGINT)  { _ in shutdown() }
signal(SIGTERM) { _ in shutdown() }
atexit { applyAuto() }

FileHandle.standardError.write(Data("gamehud-fand: activo. Fórmula en \(FanConfig.formulaPath)\n".utf8))

while true {
    if !FanConfig.isControlEnabled() {
        // Control desactivado: devolver a automático y resetear el estado.
        applyAuto()
        smoothedTemp = 0
        appliedTarget = -1
        sinceForce = 0
        sleep(2)
        continue
    }

    let params = FanConfig.readParams()
    let temps = smc.temperatures()
    let temp = max(temps.cpu ?? 0, temps.gpu ?? 0)

    // Curva efectiva segun el modo (sin tocar la curva del usuario).
    let state = FanConfig.readControlState()
    let curve: FanCurve
    switch state.mode {
    case .curve:
        curve = FanConfig.readCurve() ?? .recommended(min: limits.min, max: limits.max)
    case .quiet:
        curve = .quiet(min: limits.min, max: limits.max)
    case .turbo:
        curve = .turbo(min: limits.min, max: limits.max)
    case .boost:
        if Date().timeIntervalSince1970 < state.boostUntil {
            curve = FanCurve(points: [FanCurvePoint(temp: 0, rpm: limits.max)]) // plano al maximo
        } else {
            curve = FanConfig.readCurve() ?? .recommended(min: limits.min, max: limits.max)
        }
    }

    if temp > 0 {
        // Suavizar la temperatura antes de consultar la curva.
        smoothedTemp = smoothedTemp == 0
            ? temp
            : params.alpha * temp + (1 - params.alpha) * smoothedTemp
        let target = curve.rpm(forTemp: smoothedTemp, min: limits.min, max: limits.max)

        // Escribir solo si el cambio supera la banda muerta o toca reasegurar.
        let needWrite = appliedTarget < 0
            || abs(target - appliedTarget) >= params.deadbandRPM
            || sinceForce >= params.forceEvery
        if needWrite {
            if smc.setFanTargetRPM(target, fan: 0) {
                controlling = true
                appliedTarget = target
                sinceForce = 0
            }
        } else {
            sinceForce += 1
        }
    }

    sleep(2)
}
