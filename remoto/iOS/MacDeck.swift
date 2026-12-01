import SwiftUI
import UIKit

// La "mitad de abajo" de la notebook: teclado tipo MacBook + trackpad.

struct MacDeck: View {
    @EnvironmentObject var session: RemoteSession
    @ObservedObject var voice: VoiceTyper
    let onHelp: () -> Void
    let onExit: () -> Void

    var body: some View {
        GeometryReader { geo in
            let keyboardHeight = max(0, min(geo.size.height * 0.56, 5 * 48 + 4 * 5))
            VStack(spacing: 10) {
                MacKeyboardView()
                    .frame(height: keyboardHeight)

                HStack(alignment: .center, spacing: 10) {
                    VStack(spacing: 10) {
                        PalmButton(systemImage: voice.isListening ? "mic.fill" : "mic",
                                   label: voice.isListening ? "Dejar de dictar" : "Dictado",
                                   highlighted: voice.isListening) { voice.toggle() }
                        PalmButton(systemImage: "questionmark", label: "Ayuda", action: onHelp)
                    }
                    .frame(maxWidth: .infinity)

                    TrackpadRepresentable(screen: session.screenView)
                        .background(
                            RoundedRectangle(cornerRadius: 14, style: .continuous)
                                .fill(Color(white: 0.11))
                        )
                        .overlay(
                            RoundedRectangle(cornerRadius: 14, style: .continuous)
                                .stroke(.white.opacity(0.10), lineWidth: 1)
                        )
                        .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
                        .frame(width: max(0, geo.size.width * 0.56))
                        .accessibilityLabel("Trackpad")

                    VStack(spacing: 10) {
                        Menu {
                            ShortcutsMenuContent(onHelp: onHelp)
                        } label: {
                            PalmLabel(systemImage: "command")
                        }
                        .accessibilityLabel("Atajos del Mac")
                        PalmButton(systemImage: "rectangle.portrait.and.arrow.right",
                                   label: "Salir del modo notebook", action: onExit)
                    }
                    .frame(maxWidth: .infinity)
                }
                .frame(maxHeight: .infinity)
            }
            .padding(.horizontal, 8)
            .padding(.top, 10)
            .padding(.bottom, 12)
        }
        .background(
            LinearGradient(colors: [Color(white: 0.09), Color(white: 0.05)],
                           startPoint: .top, endPoint: .bottom)
        )
    }
}

// MARK: - Botones de los "apoyamanos"

private struct PalmButton: View {
    let systemImage: String
    /// Lo que lee VoiceOver.
    let label: String
    var highlighted = false
    let action: () -> Void

    var body: some View {
        Button(action: action) { PalmLabel(systemImage: systemImage, highlighted: highlighted) }
            .buttonStyle(.plain)
            .accessibilityLabel(Text(label))
            .accessibilityAddTraits(highlighted ? .isSelected : [])
    }
}

private struct PalmLabel: View {
    let systemImage: String
    var highlighted = false

    var body: some View {
        Image(systemName: systemImage)
            .font(.system(size: 17, weight: .medium))
            .foregroundStyle(highlighted ? Color.black : Color.white.opacity(0.85))
            .frame(width: 46, height: 46)
            .background(highlighted ? Color.white : Color.white.opacity(0.10), in: Circle())
            .contentShape(Circle())
    }
}

// MARK: - Trackpad

struct TrackpadRepresentable: UIViewRepresentable {
    let screen: RemoteScreenView
    func makeUIView(context: Context) -> TrackpadSurfaceView { TrackpadSurfaceView(target: screen) }
    func updateUIView(_ uiView: TrackpadSurfaceView, context: Context) {}
}

/// Superficie táctil que se comporta como el trackpad de una MacBook.
final class TrackpadSurfaceView: UIView, UIGestureRecognizerDelegate {
    private weak var target: RemoteScreenView?
    private var dragLast = CGPoint.zero
    private let clickFeedback = UIImpactFeedbackGenerator(style: .rigid)

    init(target: RemoteScreenView) {
        self.target = target
        super.init(frame: .zero)
        backgroundColor = .clear
        isMultipleTouchEnabled = true

        let move = UIPanGestureRecognizer(target: self, action: #selector(handleMove(_:)))
        move.minimumNumberOfTouches = 1
        move.maximumNumberOfTouches = 1
        let scroll = UIPanGestureRecognizer(target: self, action: #selector(handleScroll(_:)))
        scroll.minimumNumberOfTouches = 2
        scroll.maximumNumberOfTouches = 2
        let tap = UITapGestureRecognizer(target: self, action: #selector(handleTap(_:)))
        let twoFingerTap = UITapGestureRecognizer(target: self, action: #selector(handleRightClick(_:)))
        twoFingerTap.numberOfTouchesRequired = 2
        let press = UILongPressGestureRecognizer(target: self, action: #selector(handleDrag(_:)))
        press.minimumPressDuration = 0.3

        for g in [move, scroll, tap, twoFingerTap, press] as [UIGestureRecognizer] {
            addGestureRecognizer(g)
        }
        for direction in [UISwipeGestureRecognizer.Direction.left, .right, .up, .down] {
            let swipe = UISwipeGestureRecognizer(target: self, action: #selector(handleSwipe(_:)))
            swipe.direction = direction
            swipe.numberOfTouchesRequired = 3
            addGestureRecognizer(swipe)
        }
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) no se usa") }

    override func touchesBegan(_ touches: Set<UITouch>, with event: UIEvent?) {
        target?.cancelMomentum()
        super.touchesBegan(touches, with: event)
    }

    @objc private func handleMove(_ g: UIPanGestureRecognizer) {
        let t = g.translation(in: self)
        g.setTranslation(.zero, in: self)
        target?.trackpadMove(translation: t, velocity: g.velocity(in: self))
    }

    @objc private func handleScroll(_ g: UIPanGestureRecognizer) {
        let t = g.translation(in: self)
        g.setTranslation(.zero, in: self)
        target?.scrollGesture(translation: t, velocity: g.velocity(in: self), state: g.state)
    }

    @objc private func handleTap(_ g: UITapGestureRecognizer) {
        clickFeedback.impactOccurred(intensity: 0.7)
        target?.clickAtCursor(.left)
    }

    @objc private func handleRightClick(_ g: UITapGestureRecognizer) {
        clickFeedback.impactOccurred(intensity: 0.7)
        target?.clickAtCursor(.right)
    }

    @objc private func handleDrag(_ g: UILongPressGestureRecognizer) {
        let location = g.location(in: self)
        switch g.state {
        case .began:
            dragLast = location
            target?.setDragging(true)
        case .changed:
            target?.dragMove(by: CGPoint(x: location.x - dragLast.x, y: location.y - dragLast.y))
            dragLast = location
        default:
            target?.setDragging(false)
        }
    }

    @objc private func handleSwipe(_ g: UISwipeGestureRecognizer) {
        target?.spaceSwipe(g.direction)
    }
}

// MARK: - Teclado tipo MacBook

private struct KeySpec {
    enum Kind {
        case char(String, shifted: String)
        case key(UInt16)
        case modifier(KeyModifiers)
        case shift
        case capsLock
        case arrowsUpDown
    }

    let kind: Kind
    var width: CGFloat = 1
    var label: String? = nil
    var symbol: String? = nil
    var repeats = false

    static func c(_ base: String, _ shifted: String? = nil) -> KeySpec {
        KeySpec(kind: .char(base, shifted: shifted ?? base.uppercased()))
    }
}

struct MacKeyboardView: View {
    @EnvironmentObject private var session: RemoteSession
    @State private var shift: ShiftState = .off

    private enum ShiftState { case off, once, locked }

    private static let rows: [[KeySpec]] = [
        [KeySpec(kind: .key(KeyCode.escape), label: "esc"),
         .c("1", "!"), .c("2", "\""), .c("3", "#"), .c("4", "$"), .c("5", "%"),
         .c("6", "&"), .c("7", "/"), .c("8", "("), .c("9", ")"), .c("0", "="), .c("?", "¿"),
         KeySpec(kind: .key(KeyCode.delete), width: 1.5, symbol: "delete.left", repeats: true)],
        [KeySpec(kind: .key(KeyCode.tab), width: 1.5, symbol: "arrow.right.to.line"),
         .c("q"), .c("w"), .c("e"), .c("r"), .c("t"), .c("y"), .c("u"), .c("i"), .c("o"), .c("p"),
         .c("@", "¡"), .c("+", "*")],
        [KeySpec(kind: .capsLock, width: 1.75, symbol: "capslock"),
         .c("a"), .c("s"), .c("d"), .c("f"), .c("g"), .c("h"), .c("j"), .c("k"), .c("l"), .c("ñ", "Ñ"),
         KeySpec(kind: .key(KeyCode.returnKey), width: 1.75, symbol: "return")],
        [KeySpec(kind: .shift, width: 2.25, symbol: "shift"),
         .c("z"), .c("x"), .c("c"), .c("v"), .c("b"), .c("n"), .c("m"), .c(",", ";"), .c(".", ":"), .c("-", "_"),
         KeySpec(kind: .shift, width: 1.25, symbol: "shift")],
        [KeySpec(kind: .modifier(.control), label: "⌃"),
         KeySpec(kind: .modifier(.option), label: "⌥"),
         KeySpec(kind: .modifier(.command), width: 1.25, label: "⌘"),
         KeySpec(kind: .char(" ", shifted: " "), width: 6),
         KeySpec(kind: .modifier(.command), width: 1.25, label: "⌘"),
         KeySpec(kind: .key(KeyCode.left), symbol: "arrowtriangle.left.fill", repeats: true),
         KeySpec(kind: .arrowsUpDown),
         KeySpec(kind: .key(KeyCode.right), symbol: "arrowtriangle.right.fill", repeats: true)],
    ]

    var body: some View {
        GeometryReader { geo in
            let spacing: CGFloat = 5
            let rowHeight = max(0, (geo.size.height - spacing * 4) / 5)
            VStack(spacing: spacing) {
                ForEach(0..<Self.rows.count, id: \.self) { r in
                    let row = Self.rows[r]
                    let units = row.reduce(CGFloat(0)) { $0 + $1.width }
                    let unit = max(0, (geo.size.width - spacing * CGFloat(row.count - 1)) / max(units, 1))
                    HStack(spacing: spacing) {
                        ForEach(0..<row.count, id: \.self) { i in
                            keyView(row[i])
                                .frame(width: unit * row[i].width, height: rowHeight)
                        }
                    }
                }
            }
        }
    }

    // MARK: Teclas

    @ViewBuilder
    private func keyView(_ spec: KeySpec) -> some View {
        switch spec.kind {
        case .arrowsUpDown:
            VStack(spacing: 2) {
                KeyCap(repeats: true, name: "flecha arriba", action: { press(KeyCode.up) }) {
                    Image(systemName: "arrowtriangle.up.fill").font(.system(size: 9))
                }
                KeyCap(repeats: true, name: "flecha abajo", action: { press(KeyCode.down) }) {
                    Image(systemName: "arrowtriangle.down.fill").font(.system(size: 9))
                }
            }
        default:
            KeyCap(highlighted: isHighlighted(spec), repeats: spec.repeats,
                   name: accessibilityName(spec), action: { tap(spec) }) {
                keyLabel(spec)
            }
        }
    }

    @ViewBuilder
    private func keyLabel(_ spec: KeySpec) -> some View {
        switch spec.kind {
        case let .char(base, shifted):
            if base == " " {
                EmptyView()
            } else if base.first?.isLetter == true {
                Text(shift == .off ? base : shifted)
                    .font(.system(size: 17))
            } else {
                VStack(spacing: 0) {
                    Text(shifted).font(.system(size: 10)).opacity(shift == .off ? 0.55 : 1)
                    Text(base).font(.system(size: 14)).opacity(shift == .off ? 1 : 0.55)
                }
            }
        case .shift:
            Image(systemName: shift == .off ? "shift" : "shift.fill").font(.system(size: 14))
        case .capsLock:
            Image(systemName: shift == .locked ? "capslock.fill" : "capslock").font(.system(size: 14))
        default:
            if let symbol = spec.symbol {
                Image(systemName: symbol).font(.system(size: 13))
            } else {
                Text(spec.label ?? "").font(.system(size: 13, weight: .medium))
            }
        }
    }

    /// Lo que lee VoiceOver para cada tecla.
    private func accessibilityName(_ spec: KeySpec) -> String {
        switch spec.kind {
        case let .char(base, shifted):
            if base == " " { return "espacio" }
            return shift == .off ? base : shifted
        case .key(let code):
            switch code {
            case KeyCode.escape: return "escape"
            case KeyCode.delete: return "borrar"
            case KeyCode.tab: return "tabulador"
            case KeyCode.returnKey: return "retorno"
            case KeyCode.left: return "flecha izquierda"
            case KeyCode.right: return "flecha derecha"
            case KeyCode.up: return "flecha arriba"
            case KeyCode.down: return "flecha abajo"
            default: return spec.label ?? "tecla"
            }
        case .modifier(let m):
            if m == .control { return "control" }
            if m == .option { return "opción" }
            if m == .command { return "comando" }
            return spec.label ?? "modificador"
        case .shift:
            return "mayúsculas"
        case .capsLock:
            return "bloqueo de mayúsculas"
        case .arrowsUpDown:
            return "flechas"
        }
    }

    private func isHighlighted(_ spec: KeySpec) -> Bool {
        switch spec.kind {
        case .modifier(let m): return session.stickyModifiers.contains(m)
        case .shift: return shift != .off
        case .capsLock: return shift == .locked
        default: return false
        }
    }

    private func tap(_ spec: KeySpec) {
        switch spec.kind {
        case let .char(base, shifted):
            let shiftOn = shift != .off
            let mods = session.stickyModifiers
            if !mods.isEmpty, let ch = base.first, let mapped = KeyCode.forCharacter(ch) {
                // Atajo (⌘C, ⌥←…): mandamos la tecla física con modificadores.
                session.shortcut(mapped.code, shiftOn ? mods.union(.shift) : mods)
                session.stickyModifiers = []
            } else {
                // Texto: se escribe tal cual, sin importar la distribución de teclado del Mac.
                session.sendText(shiftOn ? shifted : base)
            }
            consumeShift()
        case .key(let code):
            press(code)
        case .modifier(let m):
            session.toggleModifier(m)
        case .shift:
            shift = shift == .off ? .once : .off
        case .capsLock:
            shift = shift == .locked ? .off : .locked
        case .arrowsUpDown:
            break
        }
    }

    private func press(_ code: UInt16) {
        session.press(code, extra: shift != .off ? [.shift] : [])
        consumeShift()
    }

    private func consumeShift() {
        if shift == .once { shift = .off }
    }
}

/// Tiempo máximo de repetición continua: si el dedo "queda apoyado" (por ejemplo, porque
/// el sistema se quedó con el toque), la tecla deja de repetir sola.
private let keyRepeatLimit: TimeInterval = 5

/// Una tecla: se dispara al apoyar el dedo (como un teclado real) y repite si se mantiene.
private struct KeyCap<Label: View>: View {
    let highlighted: Bool
    let repeats: Bool
    /// Lo que lee VoiceOver.
    let name: String
    let action: () -> Void
    let label: Label

    /// Vuelve sola a false cuando el toque termina o se cancela (gesto del sistema,
    /// Centro de control, una llamada…), así la repetición nunca queda trabada.
    @GestureState private var isTouching = false
    @State private var pressed = false
    @State private var repeatTask: Task<Void, Never>?
    @Environment(\.scenePhase) private var scenePhase

    private static var feedback: UIImpactFeedbackGenerator { UIImpactFeedbackGenerator(style: .light) }

    init(highlighted: Bool = false, repeats: Bool = false, name: String,
         action: @escaping () -> Void, @ViewBuilder label: () -> Label) {
        self.highlighted = highlighted
        self.repeats = repeats
        self.name = name
        self.action = action
        self.label = label()
    }

    var body: some View {
        label
            .foregroundStyle(highlighted ? Color.black : Color.white)
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .background(
                RoundedRectangle(cornerRadius: 6, style: .continuous)
                    .fill(pressed ? Color(white: 0.42) : highlighted ? Color.white : Color(white: 0.17))
                    .shadow(color: .black.opacity(0.6), radius: 0, y: 1)
            )
            .contentShape(Rectangle())
            .gesture(
                DragGesture(minimumDistance: 0)
                    .updating($isTouching) { _, touching, _ in touching = true }
            )
            .onChange(of: isTouching) { _, down in
                if down {
                    pressed = true
                    fire()
                    if repeats { startRepeating() }
                } else {
                    release()
                }
            }
            .onChange(of: scenePhase) { _, phase in
                if phase != .active { release() }
            }
            .onDisappear { release() }
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(Text(name))
            .accessibilityAddTraits(highlighted ? [.isButton, .isSelected] : .isButton)
            .accessibilityAction { fire() }
    }

    private func fire() {
        Self.feedback.impactOccurred(intensity: 0.5)
        action()
    }

    private func release() {
        pressed = false
        stopRepeating()
    }

    private func startRepeating() {
        stopRepeating()
        let repeatAction = action
        repeatTask = Task { @MainActor in
            try? await Task.sleep(nanoseconds: 400_000_000)
            let deadline = Date().addingTimeInterval(keyRepeatLimit)
            while !Task.isCancelled, pressed, Date() < deadline {
                repeatAction()
                try? await Task.sleep(nanoseconds: 70_000_000)
            }
        }
    }

    private func stopRepeating() {
        repeatTask?.cancel()
        repeatTask = nil
    }
}
