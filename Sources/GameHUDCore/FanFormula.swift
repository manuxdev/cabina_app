//
//  FanFormula.swift  (GameHUDCore)
//  Evaluador seguro de expresiones (sin eval). Parser recursivo descendente.
//
//  Variables: temp, cpuTemp, gpuTemp, watts, cpu, gpu, minRPM, maxRPM
//  Funciones: min, max, clamp(lo,hi,x), abs, round, floor, ceil, sqrt
//  Operadores: + - * / ^  y paréntesis.
//

import Foundation

public struct FormulaError: Error {
    public let message: String
    public init(message: String) { self.message = message }
}

public enum FanFormula {
    public static func evaluate(_ expression: String, vars: [String: Double]) throws -> Double {
        var parser = Parser(expression, vars: vars)
        let value = try parser.parseExpression()
        try parser.expectEnd()
        return value
    }
}

private enum Token: Equatable {
    case number(Double)
    case ident(String)
    case op(Character)
    case lparen, rparen, comma
    case invalid(Character)
}

private struct Parser {
    private let tokens: [Token]
    private var pos = 0
    private let vars: [String: Double]

    init(_ s: String, vars: [String: Double]) {
        self.vars = vars
        self.tokens = Parser.tokenize(s)
    }

    private static func tokenize(_ s: String) -> [Token] {
        var tokens: [Token] = []
        let chars = Array(s)
        var i = 0
        while i < chars.count {
            let c = chars[i]
            if c.isWhitespace { i += 1; continue }
            if c.isNumber || c == "." {
                var num = ""
                while i < chars.count, chars[i].isNumber || chars[i] == "." { num.append(chars[i]); i += 1 }
                tokens.append(.number(Double(num) ?? .nan)); continue
            }
            if c.isLetter || c == "_" {
                var id = ""
                while i < chars.count, chars[i].isLetter || chars[i].isNumber || chars[i] == "_" { id.append(chars[i]); i += 1 }
                tokens.append(.ident(id)); continue
            }
            switch c {
            case "(": tokens.append(.lparen)
            case ")": tokens.append(.rparen)
            case ",": tokens.append(.comma)
            case "+", "-", "*", "/", "^": tokens.append(.op(c))
            default: tokens.append(.invalid(c))
            }
            i += 1
        }
        return tokens
    }

    private var current: Token? { pos < tokens.count ? tokens[pos] : nil }
    private mutating func advance() { pos += 1 }

    func expectEnd() throws {
        guard pos >= tokens.count else { throw FormulaError(message: "símbolo inesperado al final") }
    }

    mutating func parseExpression() throws -> Double {
        var value = try parseTerm()
        while case .op(let o)? = current, o == "+" || o == "-" {
            advance()
            let rhs = try parseTerm()
            value = (o == "+") ? value + rhs : value - rhs
        }
        return value
    }

    private mutating func parseTerm() throws -> Double {
        var value = try parseFactor()
        while case .op(let o)? = current, o == "*" || o == "/" {
            advance()
            let rhs = try parseFactor()
            if o == "/" {
                guard rhs != 0 else { throw FormulaError(message: "división por cero") }
                value /= rhs
            } else { value *= rhs }
        }
        return value
    }

    private mutating func parseFactor() throws -> Double {
        let base = try parseUnary()
        if case .op("^")? = current {
            advance()
            let exp = try parseFactor()
            return pow(base, exp)
        }
        return base
    }

    private mutating func parseUnary() throws -> Double {
        if case .op(let o)? = current, o == "+" || o == "-" {
            advance()
            let v = try parseUnary()
            return o == "-" ? -v : v
        }
        return try parsePrimary()
    }

    private mutating func parsePrimary() throws -> Double {
        switch current {
        case .number(let n):
            guard !n.isNaN else { throw FormulaError(message: "número inválido") }
            advance(); return n
        case .ident(let name):
            advance()
            if case .lparen? = current {
                advance()
                var args: [Double] = []
                if case .rparen? = current {
                } else {
                    args.append(try parseExpression())
                    while case .comma? = current { advance(); args.append(try parseExpression()) }
                }
                guard case .rparen? = current else { throw FormulaError(message: "falta ')' en \(name)(") }
                advance()
                return try callFunction(name, args)
            }
            guard let v = vars[name] else { throw FormulaError(message: "variable desconocida: \(name)") }
            return v
        case .lparen:
            advance()
            let v = try parseExpression()
            guard case .rparen? = current else { throw FormulaError(message: "falta ')'") }
            advance()
            return v
        case .invalid(let c):
            throw FormulaError(message: "carácter inválido: \(c)")
        default:
            throw FormulaError(message: "se esperaba un valor")
        }
    }

    private func callFunction(_ name: String, _ a: [Double]) throws -> Double {
        func need(_ n: Int) throws {
            guard a.count == n else { throw FormulaError(message: "\(name) espera \(n) argumento(s)") }
        }
        switch name {
        case "min":   try need(2); return Swift.min(a[0], a[1])
        case "max":   try need(2); return Swift.max(a[0], a[1])
        case "clamp": try need(3); return Swift.min(a[1], Swift.max(a[0], a[2]))
        case "abs":   try need(1); return Swift.abs(a[0])
        case "round": try need(1); return a[0].rounded()
        case "floor": try need(1); return a[0].rounded(.down)
        case "ceil":  try need(1); return a[0].rounded(.up)
        case "sqrt":  try need(1); return a[0] < 0 ? .nan : a[0].squareRoot()
        default:      throw FormulaError(message: "función desconocida: \(name)")
        }
    }
}
