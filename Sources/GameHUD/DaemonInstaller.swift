//
//  DaemonInstaller.swift
//  Instala/desinstala gamehud-fand como LaunchDaemon root, desde la app, usando
//  el diálogo de administrador de macOS (osascript "with administrator privileges").
//  El binario del daemon viaja dentro del .app (Contents/Resources/gamehud-fand).
//

import Foundation
import GameHUDCore

enum DaemonInstaller {
    static let label = "com.manu.gamehud.fand"
    static let plistPath = "/Library/LaunchDaemons/com.manu.gamehud.fand.plist"
    static let destBinary = "/Library/Application Support/GameHUD/gamehud-fand"

    static var isInstalled: Bool {
        FileManager.default.fileExists(atPath: plistPath)
    }

    /// Versión del daemon instalado, preguntándosela al propio binario.
    /// `nil` si no responde: son las copias anteriores a que existiera `--version`.
    static var installedVersion: String? {
        guard FileManager.default.isExecutableFile(atPath: destBinary) else { return nil }
        let p = Process()
        p.executableURL = URL(fileURLWithPath: destBinary)
        p.arguments = ["--version"]
        let pipe = Pipe()
        p.standardOutput = pipe
        p.standardError = Pipe()
        guard (try? p.run()) != nil else { return nil }
        let data = pipe.fileHandleForReading.readDataToEndOfFile()
        p.waitUntilExit()
        let text = String(data: data, encoding: .utf8)?
            .trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        return text.isEmpty ? nil : text
    }

    /// El daemon instalado es más viejo que el que trae esta app. Importa porque
    /// un daemon viejo ignora en silencio lo que no conoce: los modos Silencio,
    /// Máximo y Boost simplemente no hacían nada.
    static var needsUpdate: Bool {
        guard isInstalled else { return false }
        return installedVersion != DaemonVersion.current
    }

    /// Ruta del binario gamehud-fand empaquetado (o el de desarrollo junto al ejecutable).
    static var bundledDaemon: String? {
        if let url = Bundle.main.url(forResource: "gamehud-fand", withExtension: nil) {
            return url.path
        }
        let exeDir = Bundle.main.bundleURL.deletingLastPathComponent()
        let candidate = exeDir.appendingPathComponent("gamehud-fand").path
        return FileManager.default.fileExists(atPath: candidate) ? candidate : nil
    }

    /// Carpeta de config del usuario (la misma que escribe la GUI).
    private static var userSupportDir: String {
        (NSHomeDirectory() as NSString).appendingPathComponent("Library/Application Support/GameHUD")
    }

    // MARK: - Acciones (devuelven éxito en el hilo principal)

    static func install(completion: @escaping (Bool, String?) -> Void) {
        guard let src = bundledDaemon else {
            completion(false, "No se encontró el binario gamehud-fand dentro de la app.")
            return
        }

        // Plist en temporal (lo moverá el script con privilegios).
        let tmp = NSTemporaryDirectory()
        let tmpPlist = (tmp as NSString).appendingPathComponent("\(label).plist")
        let tmpScript = (tmp as NSString).appendingPathComponent("gamehud_install.sh")

        let plist = """
        <?xml version="1.0" encoding="UTF-8"?>
        <!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
        <plist version="1.0">
        <dict>
            <key>Label</key>
            <string>\(label)</string>
            <key>ProgramArguments</key>
            <array>
                <string>\(destBinary)</string>
                <string>\(userSupportDir)</string>
            </array>
            <key>RunAtLoad</key>
            <true/>
            <key>KeepAlive</key>
            <true/>
            <key>StandardErrorPath</key>
            <string>/tmp/gamehud-fand.log</string>
        </dict>
        </plist>
        """

        let script = """
        #!/bin/bash
        set -e
        mkdir -p "/Library/Application Support/GameHUD"
        cp "\(src)" "\(destBinary)"
        chown root:wheel "\(destBinary)"
        chmod 755 "\(destBinary)"
        cp "\(tmpPlist)" "\(plistPath)"
        chown root:wheel "\(plistPath)"
        chmod 644 "\(plistPath)"
        launchctl unload "\(plistPath)" 2>/dev/null || true
        launchctl load "\(plistPath)"
        """

        run(plist: plist, tmpPlist: tmpPlist, script: script, tmpScript: tmpScript,
            completion: completion)
    }

    static func uninstall(completion: @escaping (Bool, String?) -> Void) {
        let tmp = NSTemporaryDirectory()
        let tmpScript = (tmp as NSString).appendingPathComponent("gamehud_uninstall.sh")
        let script = """
        #!/bin/bash
        launchctl unload "\(plistPath)" 2>/dev/null || true
        rm -f "\(plistPath)"
        rm -f "\(destBinary)"
        exit 0
        """
        run(plist: nil, tmpPlist: nil, script: script, tmpScript: tmpScript, completion: completion)
    }

    // MARK: - Ejecución con privilegios

    private static func run(plist: String?, tmpPlist: String?, script: String,
                            tmpScript: String, completion: @escaping (Bool, String?) -> Void) {
        DispatchQueue.global(qos: .userInitiated).async {
            do {
                if let plist, let tmpPlist {
                    try plist.write(toFile: tmpPlist, atomically: true, encoding: .utf8)
                }
                try script.write(toFile: tmpScript, atomically: true, encoding: .utf8)

                let p = Process()
                p.launchPath = "/usr/bin/osascript"
                p.arguments = ["-e",
                    "do shell script \"/bin/bash '\(tmpScript)'\" with administrator privileges"]
                let errPipe = Pipe()
                p.standardError = errPipe
                try p.run()
                p.waitUntilExit()

                let ok = p.terminationStatus == 0
                let errData = errPipe.fileHandleForReading.readDataToEndOfFile()
                let err = String(data: errData, encoding: .utf8)

                DispatchQueue.main.async {
                    if ok { completion(true, nil) }
                    else { completion(false, (err?.isEmpty == false ? err : "Cancelado o sin permisos.")) }
                }
            } catch {
                DispatchQueue.main.async { completion(false, error.localizedDescription) }
            }
        }
    }
}
