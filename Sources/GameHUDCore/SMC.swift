//
//  SMC.swift  (GameHUDCore)
//  Cliente SMC: lectura (temp/fans/potencia) y control de ventilador (arm64).
//
//  Buffer plano de 80 bytes (SMCKeyData_t), cada campo en su offset exacto.
//  Control de ventilador portado del módulo SMC de Stats (MIT,
//  Copyright (c) 2019 Serhiy Mytrovtsiy): unlock vía Ftst / modo directo + F{id}Tg.
//

import Foundation
import IOKit

// Layout de SMCKeyData_t (80 bytes).
private let kSMCParamSize = 80
private let oKey      = 0
private let oKeyInfo  = 28   // dataSize@28, dataType@32, dataAttributes@36
private let oDataSize = 28
private let oDataType = 32
private let oResult   = 40
private let oData8    = 42
private let oData32   = 44
private let oBytes    = 48

private let kSMCHandleYPCEvent: UInt32 = 2
private let kSMCReadKey: UInt8 = 5
private let kSMCWriteKey: UInt8 = 6
private let kSMCGetKeyFromIndex: UInt8 = 8
private let kSMCGetKeyInfo: UInt8 = 9

public final class SMC {
    private var conn: io_connect_t = 0

    private var didDiscover = false
    private var cpuTempKeys: [String] = []
    private var gpuTempKeys: [String] = []
    private var fanKeys: [String] = []
    private var powerKey: String? = nil

    public private(set) var lastKernReturn: kern_return_t = 0
    public private(set) var lastResult: UInt8 = 0

    public init() {}

    // MARK: - Conexión

    @discardableResult
    public func open() -> Bool {
        let service = IOServiceGetMatchingService(kIOMainPortDefault,
                                                  IOServiceMatching("AppleSMC"))
        guard service != 0 else { return false }
        defer { IOObjectRelease(service) }
        return IOServiceOpen(service, mach_task_self_, 0, &conn) == kIOReturnSuccess
    }

    public func close() {
        if conn != 0 { IOServiceClose(conn); conn = 0 }
    }

    // MARK: - Lectura pública

    public func temperatures() -> (cpu: Double?, gpu: Double?) {
        discoverIfNeeded()
        return (average(cpuTempKeys, min: 10, max: 110),
                average(gpuTempKeys, min: 10, max: 110))
    }

    public func fanRPMs() -> [Double] {
        discoverIfNeeded()
        return fanKeys.compactMap { readNumber($0) }
    }

    public func fanLimits() -> (min: Double, max: Double)? {
        discoverIfNeeded()
        guard !fanKeys.isEmpty else { return nil }
        guard let mn = readNumber("F0Mn"), let mx = readNumber("F0Mx"), mx > mn else { return nil }
        return (mn, mx)
    }

    public func power() -> Double? {
        discoverIfNeeded()
        guard let key = powerKey else { return nil }
        return readNumber(key)
    }

    // MARK: - Control de ventilador (requiere root)

    /// Fija el rpm objetivo del ventilador. Devuelve true si la escritura tuvo éxito.
    @discardableResult
    public func setFanTargetRPM(_ rpm: Double, fan id: Int = 0) -> Bool {
        guard unlockFan(id) else { return false }
        let key = "F\(id)Tg"
        guard let info = read(key) else { return false }

        var bytes = [UInt8](repeating: 0, count: 32)
        if fourCharString(info.type) == "flt " {
            let pattern = Float(rpm).bitPattern.littleEndian
            bytes[0] = UInt8(pattern & 0xFF)
            bytes[1] = UInt8((pattern >> 8) & 0xFF)
            bytes[2] = UInt8((pattern >> 16) & 0xFF)
            bytes[3] = UInt8((pattern >> 24) & 0xFF)
        } else { // fpe2 (Intel antiguo)
            let s = Int(rpm)
            bytes[0] = UInt8((s >> 6) & 0xFF)
            bytes[1] = UInt8((s << 2) & 0xFF)
        }
        return writeWithRetry(key, bytes: bytes)
    }

    /// Devuelve el control del ventilador a automático. Llamar siempre al salir.
    @discardableResult
    public func resetFan(_ id: Int = 0) -> Bool {
        if let ftst = read("Ftst"), ftst.size > 0 {
            if ftst.bytes[0] == 0 { return true }
            return writeWithRetry("Ftst", bytes: [0])
        }
        return writeWithRetry(fanModeKey(id), bytes: [0])
    }

    private func fanModeKey(_ id: Int) -> String {
        // En Apple Silicon la clave de modo puede ser minúscula ("F0md") o mayúscula.
        if read("F\(id)md") != nil { return "F\(id)md" }
        return "F\(id)Md"
    }

    private func unlockFan(_ id: Int) -> Bool {
        let modeKey = fanModeKey(id)
        // Intento directo (M5+): escribir modo = 1 (forzado).
        if writeKey(modeKey, bytes: [1]) { return true }

        // M1–M4: desbloquear vía Ftst y esperar a que thermalmonitord ceda control.
        guard let ftst = read("Ftst"), ftst.size > 0 else { return false }
        if ftst.bytes[0] != 1 {
            guard writeWithRetry("Ftst", bytes: [1], maxAttempts: 100) else { return false }
            usleep(3_000_000)
        }
        return writeWithRetry(modeKey, bytes: [1], maxAttempts: 300, delayMicros: 100_000)
    }

    // MARK: - Descubrimiento

    private func discoverIfNeeded() {
        guard !didDiscover, conn != 0 else { return }
        didDiscover = true
        let all = allKeys()

        for k in all where k.hasPrefix("T") {
            guard let v = readNumber(k), v > 10, v < 110 else { continue }
            if k.hasPrefix("Tp") { cpuTempKeys.append(k) }
            else if k.hasPrefix("Tg") || k.hasPrefix("TG") { gpuTempKeys.append(k) }
        }

        if let n = readNumber("FNum"), n >= 1 {
            for i in 0..<Int(n) {
                let key = "F\(i)Ac"
                if readNumber(key) != nil { fanKeys.append(key) }
            }
        }

        for c in ["PSTR", "PDTR", "PMTR", "PHPC"] where all.contains(c) {
            if let v = readNumber(c), v > 0, v < 1000 { powerKey = c; break }
        }
    }

    private func average(_ keys: [String], min lo: Double, max hi: Double) -> Double? {
        guard !keys.isEmpty else { return nil }
        var vals: [Double] = []
        for k in keys { if let v = readNumber(k), v > lo, v < hi { vals.append(v) } }
        guard !vals.isEmpty else { return nil }
        return vals.reduce(0, +) / Double(vals.count)
    }

    // MARK: - Enumeración

    private func allKeys() -> [String] {
        guard let count = readKeyCount() else { return [] }
        var keys: [String] = []
        keys.reserveCapacity(Int(count))
        for index in 0..<count { if let key = keyByIndex(index) { keys.append(key) } }
        return keys
    }

    private func readKeyCount() -> UInt32? {
        guard let val = read("#KEY") else { return nil }
        let b = val.bytes
        return (UInt32(b[0]) << 24) | (UInt32(b[1]) << 16) | (UInt32(b[2]) << 8) | UInt32(b[3])
    }

    private func keyByIndex(_ index: UInt32) -> String? {
        let input = makeBuffer(); defer { input.deallocate() }
        let output = makeBuffer(); defer { output.deallocate() }
        input.storeBytes(of: kSMCGetKeyFromIndex, toByteOffset: oData8, as: UInt8.self)
        input.storeBytes(of: index, toByteOffset: oData32, as: UInt32.self)
        guard call(input, output) else { return nil }
        return fourCharString(output.load(fromByteOffset: oKey, as: UInt32.self))
    }

    // MARK: - Lectura / escritura cruda

    private func readNumber(_ key: String) -> Double? {
        guard let v = read(key) else { return nil }
        return decodeNumber(type: v.type, bytes: v.bytes, size: v.size)
    }

    private func read(_ key: String) -> (bytes: [UInt8], type: UInt32, size: UInt32)? {
        let input = makeBuffer(); defer { input.deallocate() }
        let output = makeBuffer(); defer { output.deallocate() }

        input.storeBytes(of: fourCharCode(key), toByteOffset: oKey, as: UInt32.self)
        input.storeBytes(of: kSMCGetKeyInfo, toByteOffset: oData8, as: UInt8.self)
        guard call(input, output) else { return nil }
        let dataSize = output.load(fromByteOffset: oDataSize, as: UInt32.self)
        let dataType = output.load(fromByteOffset: oDataType, as: UInt32.self)

        let input2 = makeBuffer(); defer { input2.deallocate() }
        input2.storeBytes(of: fourCharCode(key), toByteOffset: oKey, as: UInt32.self)
        memcpy(input2.advanced(by: oKeyInfo), output.advanced(by: oKeyInfo), 12)
        input2.storeBytes(of: kSMCReadKey, toByteOffset: oData8, as: UInt8.self)
        guard call(input2, output) else { return nil }

        var bytes = [UInt8](repeating: 0, count: 32)
        for i in 0..<32 { bytes[i] = output.load(fromByteOffset: oBytes + i, as: UInt8.self) }
        return (bytes, dataType, dataSize)
    }

    @discardableResult
    private func writeKey(_ key: String, bytes valueBytes: [UInt8]) -> Bool {
        let input = makeBuffer(); defer { input.deallocate() }
        let output = makeBuffer(); defer { output.deallocate() }

        // getKeyInfo para conocer dataSize/dataType de la clave.
        input.storeBytes(of: fourCharCode(key), toByteOffset: oKey, as: UInt32.self)
        input.storeBytes(of: kSMCGetKeyInfo, toByteOffset: oData8, as: UInt8.self)
        guard call(input, output) else { return false }

        let w = makeBuffer(); defer { w.deallocate() }
        let out2 = makeBuffer(); defer { out2.deallocate() }
        w.storeBytes(of: fourCharCode(key), toByteOffset: oKey, as: UInt32.self)
        memcpy(w.advanced(by: oKeyInfo), output.advanced(by: oKeyInfo), 12)
        w.storeBytes(of: kSMCWriteKey, toByteOffset: oData8, as: UInt8.self)
        let n = Swift.min(valueBytes.count, 32)
        for i in 0..<n { w.storeBytes(of: valueBytes[i], toByteOffset: oBytes + i, as: UInt8.self) }
        return call(w, out2)
    }

    @discardableResult
    private func writeWithRetry(_ key: String, bytes: [UInt8],
                                maxAttempts: Int = 10, delayMicros: UInt32 = 50_000) -> Bool {
        for attempt in 0..<maxAttempts {
            if writeKey(key, bytes: bytes) { return true }
            if attempt < maxAttempts - 1 { usleep(delayMicros) }
        }
        return false
    }

    private func call(_ input: UnsafeMutableRawPointer, _ output: UnsafeMutableRawPointer) -> Bool {
        var outputSize = kSMCParamSize
        let r = IOConnectCallStructMethod(conn, kSMCHandleYPCEvent,
                                          input, kSMCParamSize, output, &outputSize)
        lastKernReturn = r
        lastResult = output.load(fromByteOffset: oResult, as: UInt8.self)
        return r == kIOReturnSuccess && lastResult == 0
    }

    private func makeBuffer() -> UnsafeMutableRawPointer {
        let p = UnsafeMutableRawPointer.allocate(byteCount: kSMCParamSize, alignment: 4)
        p.initializeMemory(as: UInt8.self, repeating: 0, count: kSMCParamSize)
        return p
    }

    // MARK: - Decodificación

    private func decodeNumber(type: UInt32, bytes: [UInt8], size: UInt32) -> Double? {
        switch fourCharString(type) {
        case "flt ":
            guard size >= 4 else { return nil }
            let bits = UInt32(bytes[0]) | (UInt32(bytes[1]) << 8) |
                       (UInt32(bytes[2]) << 16) | (UInt32(bytes[3]) << 24)
            return Double(Float(bitPattern: bits))
        case "sp78":
            guard size >= 2 else { return nil }
            let raw = Int16(bitPattern: (UInt16(bytes[0]) << 8) | UInt16(bytes[1]))
            return Double(raw) / 256.0
        case "ui32":
            guard size >= 4 else { return nil }
            return Double((UInt32(bytes[0]) << 24) | (UInt32(bytes[1]) << 16) |
                          (UInt32(bytes[2]) << 8) | UInt32(bytes[3]))
        case "ui16":
            guard size >= 2 else { return nil }
            return Double((UInt16(bytes[0]) << 8) | UInt16(bytes[1]))
        case "ui8 ":
            return Double(bytes[0])
        default:
            return nil
        }
    }

    // MARK: - Utilidades

    private func fourCharCode(_ s: String) -> UInt32 {
        var r: UInt32 = 0
        for ch in s.utf8.prefix(4) { r = (r << 8) + UInt32(ch) }
        return r
    }

    private func fourCharString(_ code: UInt32) -> String {
        let chars = [UInt8((code >> 24) & 0xFF), UInt8((code >> 16) & 0xFF),
                     UInt8((code >> 8) & 0xFF), UInt8(code & 0xFF)]
        return String(bytes: chars, encoding: .ascii) ?? ""
    }
}
