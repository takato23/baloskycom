import Foundation
import CoreGraphics
import AppKit

/// Convierte los eventos del iPhone en eventos reales de mouse y teclado.
/// Requiere el permiso para controlar la computadora (Accesibilidad / envío de eventos).
final class InputInjector {
    private let source = CGEventSource(stateID: .hidSystemState)
    private var buttonsDown: Set<MouseButton> = []
    private var lastDown: (time: TimeInterval, point: CGPoint, button: MouseButton, count: Int)?
    private var currentClickCount: [MouseButton: Int] = [:]
    private var scrollRemainder = CGPoint.zero

    /// true mientras el iPhone mantiene apretado el botón izquierdo (arrastrando).
    var isLeftDown: Bool { buttonsDown.contains(.left) }

    func handle(_ event: InputEvent, display: CGDirectDisplayID) {
        let bounds = CGDisplayBounds(display)
        func point(_ rawX: Double, _ rawY: Double) -> CGPoint {
            let x = rawX.isFinite ? rawX : 0.5
            let y = rawY.isFinite ? rawY : 0.5
            return CGPoint(x: bounds.minX + min(max(x, 0), 1) * (bounds.width - 1),
                           y: bounds.minY + min(max(y, 0), 1) * (bounds.height - 1))
        }

        switch event {
        case let .move(x, y):
            let p = point(x, y)
            if buttonsDown.contains(.left) {
                postMouse(.leftMouseDragged, at: p, button: .left)
            } else if buttonsDown.contains(.right) {
                postMouse(.rightMouseDragged, at: p, button: .right)
            } else {
                postMouse(.mouseMoved, at: p, button: .left)
            }

        case let .button(button, down, x, y):
            setButton(button, down: down, at: point(x, y))

        case let .click(button, x, y):
            let p = point(x, y)
            postMouse(.mouseMoved, at: p, button: .left)
            setButton(button, down: true, at: p)
            setButton(button, down: false, at: p)

        case let .scroll(dx, dy, phase):
            scroll(dx: dx, dy: dy, phase: phase)

        case let .key(code, modifiers):
            press(CGKeyCode(code), modifiers: modifiers)

        case let .text(text):
            // Textos enormes se teclean de a un carácter y bloquearían la cola: se ignoran.
            guard text.count <= Wire.maxTextLength else { return }
            type(text)
        }
    }

    func releaseAll() {
        let location = CGEvent(source: nil)?.location ?? .zero
        for b in buttonsDown { setButton(b, down: false, at: location) }
        buttonsDown.removeAll()
    }

    // MARK: Mouse

    private func setButton(_ button: MouseButton, down: Bool, at p: CGPoint) {
        let cgButton: CGMouseButton
        let type: CGEventType
        switch button {
        case .left:
            cgButton = .left
            type = down ? .leftMouseDown : .leftMouseUp
        case .right:
            cgButton = .right
            type = down ? .rightMouseDown : .rightMouseUp
        case .middle:
            cgButton = .center
            type = down ? .otherMouseDown : .otherMouseUp
        }

        if down {
            let now = ProcessInfo.processInfo.systemUptime
            var count = 1
            if let last = lastDown, last.button == button,
               now - last.time < NSEvent.doubleClickInterval,
               hypot(last.point.x - p.x, last.point.y - p.y) < 8 {
                count = last.count + 1
            }
            lastDown = (now, p, button, count)
            currentClickCount[button] = count
            buttonsDown.insert(button)
        } else {
            buttonsDown.remove(button)
        }
        postMouse(type, at: p, button: cgButton, clickCount: currentClickCount[button] ?? 1)
    }

    private func postMouse(_ type: CGEventType, at p: CGPoint, button: CGMouseButton, clickCount: Int = 1) {
        guard let e = CGEvent(mouseEventSource: source, mouseType: type, mouseCursorPosition: p, mouseButton: button)
        else { return }
        e.setIntegerValueField(.mouseEventClickState, value: Int64(clickCount))
        e.post(tap: .cghidEventTap)
    }

    /// Tope por evento: Int32(Double) atrapa (crash) si el valor no entra o no es finito.
    private static let maxScrollDelta = 10_000.0

    private func scroll(dx: Double, dy: Double, phase: ScrollPhase) {
        guard dx.isFinite, dy.isFinite else { return }
        let limit = Self.maxScrollDelta
        // Acumulamos la parte decimal para no perder precisión en scrolls lentos.
        let totalX = min(max(dx + scrollRemainder.x, -limit), limit)
        let totalY = min(max(dy + scrollRemainder.y, -limit), limit)
        let ix = totalX.rounded(.towardZero)
        let iy = totalY.rounded(.towardZero)
        scrollRemainder = CGPoint(x: totalX - ix, y: totalY - iy)

        guard let e = CGEvent(scrollWheelEvent2Source: source, units: .pixel, wheelCount: 2,
                              wheel1: Int32(iy), wheel2: Int32(ix), wheel3: 0)
        else { return }
        e.setIntegerValueField(.scrollWheelEventIsContinuous, value: 1)
        switch phase {
        case .began:         e.setIntegerValueField(.scrollWheelEventScrollPhase, value: 1)
        case .changed:       e.setIntegerValueField(.scrollWheelEventScrollPhase, value: 2)
        case .ended:         e.setIntegerValueField(.scrollWheelEventScrollPhase, value: 4)
        case .momentumBegan: e.setIntegerValueField(.scrollWheelEventMomentumPhase, value: 1)
        case .momentum:      e.setIntegerValueField(.scrollWheelEventMomentumPhase, value: 2)
        case .momentumEnded: e.setIntegerValueField(.scrollWheelEventMomentumPhase, value: 3)
        }
        if phase == .ended || phase == .momentumEnded { scrollRemainder = .zero }
        if let location = CGEvent(source: nil)?.location { e.location = location }
        e.post(tap: .cghidEventTap)
    }

    // MARK: Teclado

    private func press(_ code: CGKeyCode, modifiers: KeyModifiers) {
        var modifierKeys: [(CGKeyCode, CGEventFlags)] = []
        if modifiers.contains(.control) { modifierKeys.append((CGKeyCode(KeyCode.control), .maskControl)) }
        if modifiers.contains(.option) { modifierKeys.append((CGKeyCode(KeyCode.option), .maskAlternate)) }
        if modifiers.contains(.shift) { modifierKeys.append((CGKeyCode(KeyCode.shift), .maskShift)) }
        if modifiers.contains(.command) { modifierKeys.append((CGKeyCode(KeyCode.command), .maskCommand)) }

        var flags: CGEventFlags = []
        for (key, flag) in modifierKeys {
            flags.insert(flag)
            postKey(key, down: true, flags: flags)
        }

        var keyFlags = flags
        if KeyCode.isFunctionRow(UInt16(code)) { keyFlags.insert(.maskSecondaryFn) }
        if KeyCode.isArrow(UInt16(code)) { keyFlags.insert(.maskNumericPad) }
        postKey(code, down: true, flags: keyFlags)
        postKey(code, down: false, flags: keyFlags)

        for (key, flag) in modifierKeys.reversed() {
            flags.remove(flag)
            postKey(key, down: false, flags: flags)
        }
    }

    private func postKey(_ code: CGKeyCode, down: Bool, flags: CGEventFlags) {
        guard let e = CGEvent(keyboardEventSource: source, virtualKey: code, keyDown: down) else { return }
        e.flags = flags
        e.post(tap: .cghidEventTap)
    }

    private func type(_ text: String) {
        for character in text {
            switch character {
            case "\n", "\r", "\r\n":
                press(CGKeyCode(KeyCode.returnKey), modifiers: [])
            case "\t":
                press(CGKeyCode(KeyCode.tab), modifiers: [])
            default:
                let utf16 = Array(String(character).utf16)
                for down in [true, false] {
                    guard let e = CGEvent(keyboardEventSource: source, virtualKey: 0, keyDown: down) else { continue }
                    e.flags = []
                    utf16.withUnsafeBufferPointer { buffer in
                        e.keyboardSetUnicodeString(stringLength: buffer.count, unicodeString: buffer.baseAddress)
                    }
                    e.post(tap: .cghidEventTap)
                }
            }
        }
    }
}
