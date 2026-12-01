import Foundation

/// Códigos de tecla virtuales de macOS (distribución ANSI/US).
enum KeyCode {
    static let returnKey: UInt16 = 36
    static let tab: UInt16 = 48
    static let space: UInt16 = 49
    static let delete: UInt16 = 51          // backspace
    static let escape: UInt16 = 53
    static let forwardDelete: UInt16 = 117
    static let home: UInt16 = 115
    static let end: UInt16 = 119
    static let pageUp: UInt16 = 116
    static let pageDown: UInt16 = 121
    static let left: UInt16 = 123
    static let right: UInt16 = 124
    static let down: UInt16 = 125
    static let up: UInt16 = 126

    static let command: UInt16 = 55
    static let shift: UInt16 = 56
    static let option: UInt16 = 58
    static let control: UInt16 = 59

    /// F1…F12
    static let function: [UInt16] = [122, 120, 99, 118, 96, 97, 98, 100, 101, 109, 103, 111]

    static let characters: [Character: UInt16] = [
        "a": 0, "s": 1, "d": 2, "f": 3, "h": 4, "g": 5, "z": 6, "x": 7, "c": 8, "v": 9,
        "b": 11, "q": 12, "w": 13, "e": 14, "r": 15, "y": 16, "t": 17,
        "1": 18, "2": 19, "3": 20, "4": 21, "6": 22, "5": 23, "=": 24, "9": 25, "7": 26,
        "-": 27, "8": 28, "0": 29, "]": 30, "o": 31, "u": 32, "[": 33, "i": 34, "p": 35,
        "l": 37, "j": 38, "'": 39, "k": 40, ";": 41, "\\": 42, ",": 43, "/": 44,
        "n": 45, "m": 46, ".": 47, "`": 50, " ": 49,
    ]

    /// Para combinar con modificadores (⌘C, ⌥←, etc.). Devuelve (código, requiereShift).
    static func forCharacter(_ c: Character) -> (code: UInt16, shift: Bool)? {
        guard let lower = c.lowercased().first, let code = characters[lower] else { return nil }
        return (code, c.isUppercase)
    }

    /// Teclas que en un teclado real llevan el flag Fn (flechas, F1–F12, Inicio/Fin…).
    static func isFunctionRow(_ code: UInt16) -> Bool {
        (left...up).contains(code) || function.contains(code)
            || [forwardDelete, home, end, pageUp, pageDown].contains(code)
    }

    static func isArrow(_ code: UInt16) -> Bool { (left...up).contains(code) }
}
