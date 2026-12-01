import UIKit
import AVFoundation

/// Campo de texto invisible que recibe el teclado de iOS (incluido el dictado).
final class KeyboardField: UITextField {
    var onBackspaceWhenEmpty: (() -> Void)?

    override func deleteBackward() {
        if (text ?? "").isEmpty { onBackspaceWhenEmpty?() }
        super.deleteBackward()
    }

    override func caretRect(for position: UITextPosition) -> CGRect { .zero }
}

/// Muestra el video del Mac y traduce los gestos a eventos de mouse/teclado.
///
/// Modo trackpad:
///   1 dedo arrastrar → mover puntero · tocar → clic · tocar 2 veces → doble clic
///   mantener y arrastrar → arrastrar (clic sostenido)
///   2 dedos tocar → clic derecho · 2 dedos arrastrar → scroll (con inercia)
///   pellizcar → zoom local · 3 dedos ←/→ → cambiar de escritorio · ↑ Mission Control · ↓ App Exposé
/// Modo táctil: tocar hace clic donde tocás, arrastrar arrastra, mantener → clic derecho.
final class RemoteScreenView: UIView, UIGestureRecognizerDelegate, UITextFieldDelegate, UIDropInteractionDelegate {
    var send: ((InputEvent) -> Void)?
    var onText: ((String) -> Void)?
    var onKey: ((UInt16) -> Void)?
    var onNeedsKeyframe: (() -> Void)?
    /// Archivos/texto soltados sobre la pantalla (punto normalizado donde se soltó).
    var onDrop: (([NSItemProvider], CGPoint) -> Void)?
    /// El dedo que arrastra en el Mac salió (o volvió) de esta vista.
    var onDragOutsideChange: ((Bool) -> Void)?
    /// ¿Hay archivos arrastrándose en el Mac que se puedan traer?
    var canPullDrag: (() -> Bool)?
    /// Se soltó afuera: traer al iPhone lo que se arrastraba en el Mac.
    var onPullDrag: (() -> Void)?

    var mode: InteractionMode = .trackpad
    var pointerSpeed: CGFloat = 1.5

    var videoSize: CGSize = .zero {
        didSet { if videoSize != oldValue { layoutDisplayLayer() } }
    }
    /// Tamaño de la pantalla del Mac en puntos (para que el scroll siga al dedo).
    var remotePointsSize: CGSize = .zero

    private let displayLayer = AVSampleBufferDisplayLayer()
    private let keyboardField = KeyboardField(frame: CGRect(x: 0, y: 0, width: 1, height: 1))
    private var mirroredText = ""

    private(set) var zoom: CGFloat = 1
    private var viewOrigin: CGPoint = .zero
    private var cursor = CGPoint(x: 0.5, y: 0.5)
    private var lastLocalInput: CFTimeInterval = 0

    private var pinchStartZoom: CGFloat = 1
    private var pinchAnchor = CGPoint(x: 0.5, y: 0.5)
    private var isPinching = false
    private var dragOutside = false
    private let dropOverlay = UILabel()
    private var dragLast: CGPoint = .zero
    private var momentumLink: CADisplayLink?
    private var momentumVelocity: CGPoint = .zero
    private var momentumLastTime: CFTimeInterval = 0

    private lazy var movePan = UIPanGestureRecognizer(target: self, action: #selector(handleMovePan(_:)))
    private lazy var scrollPan = UIPanGestureRecognizer(target: self, action: #selector(handleScroll(_:)))
    private lazy var tap = UITapGestureRecognizer(target: self, action: #selector(handleTap(_:)))
    private lazy var twoFingerTap = UITapGestureRecognizer(target: self, action: #selector(handleTwoFingerTap(_:)))
    private lazy var longPress = UILongPressGestureRecognizer(target: self, action: #selector(handleLongPress(_:)))
    private lazy var pinch = UIPinchGestureRecognizer(target: self, action: #selector(handlePinch(_:)))
    private let haptic = UIImpactFeedbackGenerator(style: .medium)

    override init(frame: CGRect) {
        super.init(frame: frame)
        backgroundColor = .black
        clipsToBounds = true
        isMultipleTouchEnabled = true
        displayLayer.videoGravity = .resize
        displayLayer.backgroundColor = UIColor.black.cgColor
        layer.addSublayer(displayLayer)
        setupKeyboard()
        setupGestures()
        setupDrop()
        // VoiceOver: la pantalla del Mac es una sola superficie que recibe los gestos directamente.
        isAccessibilityElement = true
        accessibilityLabel = "Pantalla del Mac"
        accessibilityTraits = [.allowsDirectInteraction]
    }

    // MARK: Soltar archivos sobre el Mac

    private func setupDrop() {
        addInteraction(UIDropInteraction(delegate: self))
        dropOverlay.text = "Soltá para pasarlo al Mac"
        dropOverlay.textAlignment = .center
        dropOverlay.font = .systemFont(ofSize: 15, weight: .semibold)
        dropOverlay.textColor = .white
        dropOverlay.backgroundColor = UIColor.systemBlue.withAlphaComponent(0.18)
        dropOverlay.layer.borderColor = UIColor.systemBlue.cgColor
        dropOverlay.layer.borderWidth = 3
        dropOverlay.layer.cornerRadius = 12
        dropOverlay.clipsToBounds = true
        dropOverlay.isHidden = true
        dropOverlay.isUserInteractionEnabled = false
        addSubview(dropOverlay)
    }

    private func setDropHighlight(_ on: Bool) {
        dropOverlay.frame = bounds.insetBy(dx: 6, dy: 6)
        dropOverlay.isHidden = !on
    }

    func dropInteraction(_ interaction: UIDropInteraction, canHandle session: UIDropSession) -> Bool {
        onDrop != nil
    }

    func dropInteraction(_ interaction: UIDropInteraction, sessionDidEnter session: UIDropSession) {
        setDropHighlight(true)
    }

    func dropInteraction(_ interaction: UIDropInteraction, sessionDidUpdate session: UIDropSession) -> UIDropProposal {
        // El puntero del Mac sigue al dedo: ves exactamente dónde va a caer.
        cursor = normalized(session.location(in: self))
        markInput()
        sendMove()
        return UIDropProposal(operation: .copy)
    }

    func dropInteraction(_ interaction: UIDropInteraction, sessionDidExit session: UIDropSession) {
        setDropHighlight(false)
    }

    func dropInteraction(_ interaction: UIDropInteraction, sessionDidEnd session: UIDropSession) {
        setDropHighlight(false)
    }

    func dropInteraction(_ interaction: UIDropInteraction, performDrop session: UIDropSession) {
        setDropHighlight(false)
        let point = normalized(session.location(in: self))
        onDrop?(session.items.map { $0.itemProvider }, point)
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) no se usa") }

    // MARK: Video

    func enqueue(_ sample: CMSampleBuffer) {
        let renderer = displayLayer.sampleBufferRenderer
        if renderer.status == .failed {
            renderer.flush()
            onNeedsKeyframe?()
            return
        }
        renderer.enqueue(sample)
    }

    /// Descarta los cuadros pendientes pero deja la última imagen (p. ej. mientras se reconecta).
    func flushVideo() {
        displayLayer.sampleBufferRenderer.flush()
    }

    func reset() {
        displayLayer.sampleBufferRenderer.flush(removingDisplayedImage: true, completionHandler: nil)
        stopMomentum(notify: false)
        cancelActiveGestures()
        isPinching = false
        if dragOutside {
            dragOutside = false
            onDragOutsideChange?(false)
        }
        setDropHighlight(false)
        zoom = 1
        cursor = CGPoint(x: 0.5, y: 0.5)
        videoSize = .zero
        layoutDisplayLayer()
    }

    /// Corta cualquier gesto a medias (un arrastre sostenido, un pellizco…): así no queda nada
    /// "apretado" cuando se cierra la sesión. Los handlers reciben `.cancelled` y sueltan lo que tenían.
    private func cancelActiveGestures() {
        for g in gestureRecognizers ?? [] where g.isEnabled {
            switch g.state {
            case .began, .changed:
                g.isEnabled = false
                g.isEnabled = true
            default:
                break
            }
        }
    }

    override func didMoveToWindow() {
        super.didMoveToWindow()
        // CADisplayLink retiene la vista: si se va de la pantalla, cortamos la inercia.
        if window == nil { stopMomentum(notify: true) }
    }

    func resetZoom() {
        zoom = 1
        layoutDisplayLayer()
    }

    func updateRemoteCursor(_ p: CGPoint) {
        // Mientras el usuario mueve el puntero desde acá, la posición local manda.
        guard CACurrentMediaTime() - lastLocalInput > 0.4 else { return }
        cursor = CGPoint(x: clamp01(p.x), y: clamp01(p.y))
        // En modo táctil la vista no se mueve sola: si se desplazara, lo que vas a tocar
        // cambiaría de lugar bajo tu dedo. Solo en modo trackpad la vista sigue al puntero.
        if mode == .trackpad { followCursor() }
    }

    // MARK: Layout y zoom

    override func layoutSubviews() {
        super.layoutSubviews()
        layoutDisplayLayer()
    }

    private var fittedRect: CGRect {
        guard videoSize.width > 0, videoSize.height > 0, bounds.width > 0 else { return bounds }
        return AVMakeRect(aspectRatio: videoSize, insideRect: bounds)
    }

    private var contentRect: CGRect {
        let fit = fittedRect
        guard zoom > 1.001 else { return fit }
        let size = CGSize(width: fit.width * zoom, height: fit.height * zoom)
        return CGRect(origin: clampOrigin(viewOrigin, size: size), size: size)
    }

    private func clampOrigin(_ o: CGPoint, size: CGSize) -> CGPoint {
        func axis(_ v: CGFloat, _ content: CGFloat, _ view: CGFloat) -> CGFloat {
            content <= view ? (view - content) / 2 : min(0, max(view - content, v))
        }
        return CGPoint(x: axis(o.x, size.width, bounds.width), y: axis(o.y, size.height, bounds.height))
    }

    private func layoutDisplayLayer() {
        let rect = contentRect
        guard displayLayer.frame != rect else { return }
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        displayLayer.frame = rect
        CATransaction.commit()
    }

    /// Con zoom, mueve la vista solo cuando el puntero se acerca al borde.
    private func followCursor(center: Bool = false) {
        // Sin zoom la imagen no depende del puntero: no hay nada que mover.
        guard zoom > 1.001 else { return }
        let fit = fittedRect
        let size = CGSize(width: fit.width * zoom, height: fit.height * zoom)
        var origin = clampOrigin(viewOrigin, size: size)
        if center {
            origin = CGPoint(x: bounds.midX - cursor.x * size.width, y: bounds.midY - cursor.y * size.height)
        } else {
            let p = CGPoint(x: origin.x + cursor.x * size.width, y: origin.y + cursor.y * size.height)
            let mx = bounds.width * 0.2, my = bounds.height * 0.2
            if p.x < mx { origin.x += mx - p.x } else if p.x > bounds.width - mx { origin.x -= p.x - (bounds.width - mx) }
            if p.y < my { origin.y += my - p.y } else if p.y > bounds.height - my { origin.y -= p.y - (bounds.height - my) }
        }
        viewOrigin = clampOrigin(origin, size: size)
        layoutDisplayLayer()
    }

    private func normalized(_ p: CGPoint) -> CGPoint {
        let r = contentRect
        guard r.width > 0, r.height > 0 else { return cursor }
        return CGPoint(x: clamp01((p.x - r.minX) / r.width), y: clamp01((p.y - r.minY) / r.height))
    }

    private func clamp01(_ v: CGFloat) -> CGFloat { min(1, max(0, v)) }

    private func markInput() { lastLocalInput = CACurrentMediaTime() }

    private func sendMove() {
        send?(.move(x: Double(cursor.x), y: Double(cursor.y)))
    }

    // MARK: Gestos

    private func setupGestures() {
        movePan.minimumNumberOfTouches = 1
        movePan.maximumNumberOfTouches = 1
        scrollPan.minimumNumberOfTouches = 2
        scrollPan.maximumNumberOfTouches = 2
        scrollPan.allowedScrollTypesMask = .continuous   // scroll de trackpad/mouse en iPad
        twoFingerTap.numberOfTouchesRequired = 2
        longPress.minimumPressDuration = 0.35
        pinch.delegate = self
        scrollPan.delegate = self

        for g in [movePan, scrollPan, tap, twoFingerTap, longPress, pinch] as [UIGestureRecognizer] {
            addGestureRecognizer(g)
        }
        for direction in [UISwipeGestureRecognizer.Direction.left, .right, .up, .down] {
            let swipe = UISwipeGestureRecognizer(target: self, action: #selector(handleSwipe(_:)))
            swipe.direction = direction
            swipe.numberOfTouchesRequired = 3
            addGestureRecognizer(swipe)
        }
    }

    func gestureRecognizer(_ g: UIGestureRecognizer, shouldRecognizeSimultaneouslyWith other: UIGestureRecognizer) -> Bool {
        (g === pinch && other === scrollPan) || (g === scrollPan && other === pinch)
    }

    override func touchesBegan(_ touches: Set<UITouch>, with event: UIEvent?) {
        stopMomentum(notify: true)
        super.touchesBegan(touches, with: event)
    }

    @objc private func handleMovePan(_ g: UIPanGestureRecognizer) {
        markInput()
        if mode == .touch {
            let location = g.location(in: self)
            switch g.state {
            case .began:
                // El gesto arranca recién cuando el dedo ya se movió unos puntos:
                // apretamos donde se apoyó el dedo, no donde está ahora.
                let t = g.translation(in: self)
                cursor = normalized(CGPoint(x: location.x - t.x, y: location.y - t.y))
                sendMove()
                send?(.button(.left, down: true, x: Double(cursor.x), y: Double(cursor.y)))
                cursor = normalized(location)
                sendMove()
            case .changed:
                cursor = normalized(location)
                sendMove()
                // ¿El dedo se fue hacia el panel del iPhone?
                let outside = !bounds.contains(location)
                if outside != dragOutside {
                    dragOutside = outside
                    onDragOutsideChange?(outside)
                }
            default:
                if dragOutside, g.state == .ended, canPullDrag?() == true {
                    // Cancelamos el arrastre en el Mac (Esc) y traemos el archivo al iPhone.
                    send?(.key(code: KeyCode.escape, modifiers: []))
                    send?(.button(.left, down: false, x: Double(cursor.x), y: Double(cursor.y)))
                    onPullDrag?()
                } else {
                    send?(.button(.left, down: false, x: Double(cursor.x), y: Double(cursor.y)))
                }
                if dragOutside {
                    dragOutside = false
                    onDragOutsideChange?(false)
                }
            }
            // Sin followCursor(): si la vista se moviera mientras arrastrás, el punto bajo
            // el dedo cambiaría y el arrastre se iría corriendo.
            return
        }

        let t = g.translation(in: self)
        g.setTranslation(.zero, in: self)
        trackpadMove(translation: t, velocity: g.velocity(in: self))
    }

    // MARK: Control del puntero (también lo usa el trackpad del modo Mac)

    func trackpadMove(translation t: CGPoint, velocity v: CGPoint) {
        markInput()
        let acceleration = min(3.2, 0.8 + hypot(v.x, v.y) / 900)
        moveCursor(by: CGPoint(x: t.x * acceleration, y: t.y * acceleration))
    }

    func clickAtCursor(_ button: MouseButton) {
        markInput()
        send?(.click(button, x: Double(cursor.x), y: Double(cursor.y)))
    }

    func setDragging(_ down: Bool) {
        markInput()
        if down { haptic.impactOccurred() }
        send?(.button(.left, down: down, x: Double(cursor.x), y: Double(cursor.y)))
    }

    func dragMove(by delta: CGPoint) {
        markInput()
        moveCursor(by: delta)
    }

    func scrollGesture(translation t: CGPoint, velocity v: CGPoint, state: UIGestureRecognizer.State) {
        markInput()
        let f = scrollFactor
        switch state {
        case .began:
            stopMomentum(notify: true)
            if !isPinching { send?(.scroll(dx: Double(t.x * f), dy: Double(t.y * f), phase: .began)) }
        case .changed:
            if !isPinching { send?(.scroll(dx: Double(t.x * f), dy: Double(t.y * f), phase: .changed)) }
        default:
            send?(.scroll(dx: 0, dy: 0, phase: .ended))
            if !isPinching && state == .ended && hypot(v.x, v.y) > 200 {
                startMomentum(v)
            }
        }
    }

    func spaceSwipe(_ direction: UISwipeGestureRecognizer.Direction) {
        let code: UInt16
        switch direction {
        case .left: code = KeyCode.right   // escritorio siguiente
        case .right: code = KeyCode.left   // escritorio anterior
        case .up: code = KeyCode.up        // Mission Control
        default: code = KeyCode.down       // App Exposé
        }
        haptic.impactOccurred()
        send?(.key(code: code, modifiers: [.control]))
    }

    func cancelMomentum() {
        stopMomentum(notify: true)
    }

    private func moveCursor(by delta: CGPoint) {
        let r = contentRect
        guard r.width > 0, r.height > 0 else { return }
        cursor.x = clamp01(cursor.x + delta.x * pointerSpeed / r.width)
        cursor.y = clamp01(cursor.y + delta.y * pointerSpeed / r.height)
        sendMove()
        followCursor()
    }

    @objc private func handleTap(_ g: UITapGestureRecognizer) {
        markInput()
        if mode == .touch { cursor = normalized(g.location(in: self)) }
        send?(.click(.left, x: Double(cursor.x), y: Double(cursor.y)))
    }

    @objc private func handleTwoFingerTap(_ g: UITapGestureRecognizer) {
        markInput()
        if mode == .touch { cursor = normalized(g.location(in: self)) }
        send?(.click(.right, x: Double(cursor.x), y: Double(cursor.y)))
    }

    @objc private func handleLongPress(_ g: UILongPressGestureRecognizer) {
        markInput()
        let location = g.location(in: self)
        if mode == .touch {
            if g.state == .began {
                haptic.impactOccurred()
                cursor = normalized(location)
                send?(.click(.right, x: Double(cursor.x), y: Double(cursor.y)))
            }
            return
        }
        switch g.state {
        case .began:
            dragLast = location
            setDragging(true)
        case .changed:
            let d = CGPoint(x: location.x - dragLast.x, y: location.y - dragLast.y)
            dragLast = location
            dragMove(by: d)
        default:
            setDragging(false)
        }
    }

    /// Factor para que el contenido del Mac se mueva igual que el dedo.
    private var scrollFactor: CGFloat {
        let r = contentRect
        guard remotePointsSize.width > 0, r.width > 0 else { return 2 }
        return remotePointsSize.width / r.width
    }

    @objc private func handleScroll(_ g: UIPanGestureRecognizer) {
        let t = g.translation(in: self)
        g.setTranslation(.zero, in: self)
        // Con zoom en modo táctil, 2 dedos recorren la imagen (como en Fotos) en vez de hacer scroll.
        if mode == .touch && zoom > 1.001 {
            if !isPinching { panViewport(by: t) }
            return
        }
        scrollGesture(translation: t, velocity: g.velocity(in: self), state: g.state)
    }

    private func panViewport(by t: CGPoint) {
        let r = contentRect
        viewOrigin = clampOrigin(CGPoint(x: r.minX + t.x, y: r.minY + t.y), size: r.size)
        layoutDisplayLayer()
    }

    private func startMomentum(_ velocity: CGPoint) {
        momentumVelocity = velocity
        momentumLastTime = CACurrentMediaTime()
        send?(.scroll(dx: 0, dy: 0, phase: .momentumBegan))
        let link = CADisplayLink(target: self, selector: #selector(stepMomentum(_:)))
        link.add(to: .main, forMode: .common)
        momentumLink = link
    }

    @objc private func stepMomentum(_ link: CADisplayLink) {
        let now = CACurrentMediaTime()
        let dt = now - momentumLastTime
        momentumLastTime = now
        let decay = pow(0.95, dt * 60)
        momentumVelocity.x *= decay
        momentumVelocity.y *= decay
        if hypot(momentumVelocity.x, momentumVelocity.y) < 40 {
            stopMomentum(notify: true)
            return
        }
        let f = scrollFactor
        send?(.scroll(dx: Double(momentumVelocity.x * dt * f), dy: Double(momentumVelocity.y * dt * f), phase: .momentum))
    }

    private func stopMomentum(notify: Bool) {
        guard let link = momentumLink else { return }
        link.invalidate()
        momentumLink = nil
        if notify { send?(.scroll(dx: 0, dy: 0, phase: .momentumEnded)) }
    }

    /// Zoom anclado entre los dedos: el punto de la pantalla del Mac que está bajo
    /// los dedos queda fijo mientras pellizcás (y podés desplazar moviendo los dos dedos).
    @objc private func handlePinch(_ g: UIPinchGestureRecognizer) {
        let location = g.location(in: self)
        switch g.state {
        case .began:
            pinchStartZoom = zoom
            isPinching = false
            pinchAnchor = normalized(location)
        case .changed:
            if abs(g.scale - 1) > 0.08 { isPinching = true }
            guard isPinching else { return }
            zoom = min(5, max(1, pinchStartZoom * g.scale))
            let fit = fittedRect
            let size = CGSize(width: fit.width * zoom, height: fit.height * zoom)
            viewOrigin = clampOrigin(CGPoint(x: location.x - pinchAnchor.x * size.width,
                                             y: location.y - pinchAnchor.y * size.height), size: size)
            layoutDisplayLayer()
        default:
            isPinching = false
        }
    }

    @objc private func handleSwipe(_ g: UISwipeGestureRecognizer) {
        spaceSwipe(g.direction)
    }

    // MARK: Teclado

    var isKeyboardActive: Bool { keyboardField.isFirstResponder }

    private func setupKeyboard() {
        keyboardField.alpha = 0.02
        keyboardField.tintColor = .clear
        keyboardField.autocorrectionType = .no
        keyboardField.autocapitalizationType = .none
        keyboardField.spellCheckingType = .no
        keyboardField.smartQuotesType = .no
        keyboardField.smartDashesType = .no
        keyboardField.smartInsertDeleteType = .no
        keyboardField.inlinePredictionType = .no
        keyboardField.returnKeyType = .default
        keyboardField.delegate = self
        keyboardField.addTarget(self, action: #selector(textChanged), for: .editingChanged)
        keyboardField.onBackspaceWhenEmpty = { [weak self] in self?.onKey?(KeyCode.delete) }
        addSubview(keyboardField)
    }

    func setKeyboardVisible(_ visible: Bool) {
        if visible {
            keyboardField.becomeFirstResponder()
        } else {
            keyboardField.resignFirstResponder()
            resetMirror()
        }
    }

    private func resetMirror() {
        keyboardField.text = ""
        mirroredText = ""
    }

    /// Replica en el Mac cualquier cambio del campo (tipeo, autocorrección, dictado)
    /// mandando borrados + el texto nuevo.
    @objc private func textChanged() {
        guard keyboardField.markedTextRange == nil else { return }
        let newText = keyboardField.text ?? ""
        let old = Array(mirroredText)
        let new = Array(newText)
        var common = 0
        while common < old.count, common < new.count, old[common] == new[common] { common += 1 }
        for _ in 0..<(old.count - common) { onKey?(KeyCode.delete) }
        if common < new.count { onText?(String(new[common...])) }
        mirroredText = newText
        if newText.count > 400 { resetMirror() }
    }

    func textFieldShouldReturn(_ textField: UITextField) -> Bool {
        onKey?(KeyCode.returnKey)
        resetMirror()
        return false
    }
}
