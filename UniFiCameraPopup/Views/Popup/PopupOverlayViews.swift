import AppCore
import AppKit

/// What the popup chrome shows (template B). nil in crop selection mode.
struct PopupOverlayContent {
    /// „Klingel · Haustür · 10:41:07“ for a given moment (the chip ticks with the live clock);
    /// nil = „Name und Zeit einblenden“ is off (no chip).
    let chip: ((Date) -> String)?
    let cameraName: String
    /// Starting position of the mute slider (the last confirmed one).
    let mutePreset: MutePreset
    let onMute: (MutePreset) -> Void
    /// "Ansage abspielen" and the talk button; nil = camera without speaker.
    var talk: PopupTalkContent? = nil
    /// Camera sound switch (right of the talk button); nil = camera without microphone.
    var sound: PopupSoundContent? = nil
    /// Opens Einstellungen › Kameras at this camera.
    var onOpenSettings: () -> Void = {}
}

extension NSView {
    /// Resolves a token for this view's appearance; layers keep plain CGColors.
    func cgColor(_ token: ThemeColor) -> CGColor {
        var result = token.light.nsColor.cgColor
        effectiveAppearance.performAsCurrentDrawingAppearance {
            result = token.nsColor.cgColor
        }
        return result
    }
}

/// "Klingel · Haustür · 10:41": capsule `overlay`, padding 4/9, 11 pt semibold, white. Click-through.
final class OverlayChipView: NSView {
    private let label = NSTextField(labelWithString: "")
    private let text: (Date) -> String
    private var clock: Timer?

    init(text: @escaping (Date) -> String) {
        self.text = text
        super.init(frame: .zero)
        translatesAutoresizingMaskIntoConstraints = false
        wantsLayer = true
        layer?.backgroundColor = Tokens.overlay.light.nsColor.cgColor

        label.font = .monospacedDigitSystemFont(ofSize: 11, weight: .semibold)
        label.textColor = .white
        label.lineBreakMode = .byTruncatingTail
        label.translatesAutoresizingMaskIntoConstraints = false
        label.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
        addSubview(label)
        NSLayoutConstraint.activate([
            label.leadingAnchor.constraint(equalTo: leadingAnchor, constant: 9),
            label.trailingAnchor.constraint(equalTo: trailingAnchor, constant: -9),
            label.topAnchor.constraint(equalTo: topAnchor, constant: 4),
            label.bottomAnchor.constraint(equalTo: bottomAnchor, constant: -4),
        ])
        setAccessibilityElement(true)
        setAccessibilityRole(.staticText)
        tick()
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) is not used") }

    private func tick() {
        let value = text(Date())
        label.stringValue = value
        setAccessibilityLabel(value)
    }

    /// Ticks on the full second while on screen.
    override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        clock?.invalidate()
        clock = nil
        guard window != nil else { return }
        tick()
        let next = Date(timeIntervalSinceReferenceDate: Date().timeIntervalSinceReferenceDate.rounded(.down) + 1)
        let timer = Timer(fire: next, interval: 1, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated { self?.tick() }
        }
        RunLoop.main.add(timer, forMode: .common)
        clock = timer
    }

    override func layout() {
        super.layout()
        layer?.cornerRadius = bounds.height / 2
    }

    /// Clicks fall through to the video (click closes, drag pans).
    override func hitTest(_ point: NSPoint) -> NSView? { nil }
}

/// Round icon button: close 24/11, mute 24/13, pill buttons 34/16.
class CircleIconButton: FirstMouseButton {
    private let fill: ThemeColor
    private let tint: ThemeColor
    private let label: String

    init(icon: TemplateIcon, iconSize: CGFloat, diameter: CGFloat, fill: ThemeColor, tint: ThemeColor, label: String) {
        self.fill = fill
        self.tint = tint
        self.label = label
        super.init(frame: NSRect(x: 0, y: 0, width: diameter, height: diameter))
        bezelStyle = .regularSquare
        isBordered = false
        title = ""
        image = icon.nsImage(size: iconSize)
        imagePosition = .imageOnly
        imageScaling = .scaleNone
        wantsLayer = true
        layer?.cornerRadius = diameter / 2
        toolTip = label
        setAccessibilityLabel(label)
        translatesAutoresizingMaskIntoConstraints = false
        NSLayoutConstraint.activate([
            widthAnchor.constraint(equalToConstant: diameter),
            heightAnchor.constraint(equalToConstant: diameter),
        ])
        applyColors()
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) is not used") }

    override func viewDidChangeEffectiveAppearance() {
        super.viewDidChangeEffectiveAppearance()
        applyColors()
    }

    /// While the webhook runs: half transparent, no second click.
    func showRunning() {
        isEnabled = false
        alphaValue = 0.5
    }

    /// 1.5 s green (ok) or orange (error, message in the tooltip), then back to normal.
    func showResult(error: String?) {
        alphaValue = 1
        contentTintColor = error == nil ? .systemGreen : .systemOrange
        if let error { toolTip = "\(label): \(error)" }
        DispatchQueue.main.asyncAfter(deadline: .now() + 1.5) { [weak self] in
            guard let self else { return }
            self.contentTintColor = self.tint.nsColor
            self.toolTip = self.label
            self.isEnabled = true
        }
    }

    /// Highlighted state (`accent` fill, white symbol); survives appearance changes.
    var isAccented = false {
        didSet { applyColors() }
    }

    private func applyColors() {
        layer?.backgroundColor = cgColor(isAccented ? Tokens.accent : fill)
        contentTintColor = isAccented ? .white : tint.nsColor
    }
}

/// Text with template padding (menu header 4/8, menu item 5/8).
final class PaddedLabel: NSView {
    let label = NSTextField(labelWithString: "")

    init(text: String, size: CGFloat, weight: NSFont.Weight = .regular, color: ThemeColor, vertical: CGFloat = 4, horizontal: CGFloat = 8) {
        super.init(frame: .zero)
        translatesAutoresizingMaskIntoConstraints = false
        label.stringValue = text
        label.font = .systemFont(ofSize: size, weight: weight)
        label.textColor = color.nsColor
        label.lineBreakMode = .byTruncatingTail
        label.translatesAutoresizingMaskIntoConstraints = false
        addSubview(label)
        NSLayoutConstraint.activate([
            label.leadingAnchor.constraint(equalTo: leadingAnchor, constant: horizontal),
            label.trailingAnchor.constraint(lessThanOrEqualTo: trailingAnchor, constant: -horizontal),
            label.topAnchor.constraint(equalTo: topAnchor, constant: vertical),
            label.bottomAnchor.constraint(equalTo: bottomAnchor, constant: -vertical),
        ])
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) is not used") }
}

/// Vertical mute slider: 15 Min (top) … 24 Std, Heute (bottom). Track 4 `toggleOff`, filled
/// `accent` down to the knob (14, white); labels right of the track, the chosen one 12/600 `fg`,
/// the others 11 `muted`. Shared by the popup mute menu and the menu bar panel.
/// Fewer labels on tight pitches (`MuteMenuLayout.labels`).
final class MuteSliderView: NSView {
    static let stops = MutePreset.allCases
    private static let inset: CGFloat = 8
    private static let trackX: CGFloat = 10
    private static let labelX: CGFloat = 26

    var onChange: ((MutePreset) -> Void)?

    var selected: MutePreset {
        didSet {
            guard selected != oldValue else { return }
            needsDisplay = true
            NSAccessibility.post(element: self, notification: .valueChanged)
        }
    }

    var pitch: CGFloat = MuteMenuLayout.maximumPitch {
        didSet {
            pitch = min(max(pitch, MuteMenuLayout.minimumPitch), MuteMenuLayout.maximumPitch)
            if pitch != oldValue {
                invalidateIntrinsicContentSize()
                needsDisplay = true
            }
        }
    }

    private var scrollDelta: CGFloat = 0

    init(selected: MutePreset) {
        self.selected = selected
        super.init(frame: .zero)
        translatesAutoresizingMaskIntoConstraints = false
        setAccessibilityElement(true)
        setAccessibilityRole(.slider)
        setAccessibilityLabel("Dauer")
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) is not used") }

    /// Height of everything but the stops: `pitch` = (available − this) / (stops − 1).
    static let fixedHeight: CGFloat = 2 * inset

    override var isFlipped: Bool { true }
    override var intrinsicContentSize: NSSize {
        NSSize(width: NSView.noIntrinsicMetric, height: Self.fixedHeight + pitch * CGFloat(Self.stops.count - 1))
    }

    private var selectedIndex: Int { Self.stops.firstIndex(of: selected) ?? 0 }

    private func y(_ index: Int) -> CGFloat { Self.inset + CGFloat(index) * pitch }

    private func showsLabel(_ index: Int) -> Bool {
        if index == selectedIndex { return true }
        switch MuteMenuLayout.labels(pitch: pitch) {
        case .all: return true
        case .alternate: return index % 2 == 0 && abs(index - selectedIndex) != 1
        case .chosenOnly: return false
        }
    }

    override func draw(_ dirtyRect: NSRect) {
        effectiveAppearance.performAsCurrentDrawingAppearance {
            let last = Self.stops.count - 1
            let x = Self.trackX
            let sel = selectedIndex
            Tokens.toggleOff.nsColor.setFill()
            NSBezierPath(roundedRect: NSRect(x: x - 2, y: y(0) - 2, width: 4, height: y(last) - y(0) + 4),
                         xRadius: 2, yRadius: 2).fill()
            Tokens.accent.nsColor.setFill()
            NSBezierPath(roundedRect: NSRect(x: x - 2, y: y(0) - 2, width: 4, height: y(sel) - y(0) + 4),
                         xRadius: 2, yRadius: 2).fill()
            for index in 0...last where index != sel {
                (index < sel ? Tokens.accent : Tokens.toggleOff).nsColor.setFill()
                NSBezierPath(ovalIn: NSRect(x: x - 3, y: y(index) - 3, width: 6, height: 6)).fill()
            }
            for (index, stop) in Self.stops.enumerated() where showsLabel(index) {
                let chosen = index == sel
                let text = NSAttributedString(string: stop.sliderLabel, attributes: [
                    .font: NSFont.systemFont(ofSize: chosen ? 12 : 11, weight: chosen ? .semibold : .regular),
                    .foregroundColor: (chosen ? Tokens.fg : Tokens.muted).nsColor,
                ])
                let size = text.size()
                text.draw(at: NSPoint(x: Self.labelX, y: y(index) - size.height / 2))
            }
            let knob = NSRect(x: x - 7, y: y(sel) - 7, width: 14, height: 14)
            NSGraphicsContext.saveGraphicsState()
            let shadow = NSShadow()
            shadow.shadowColor = NSColor.black.withAlphaComponent(0.3)
            shadow.shadowBlurRadius = 2
            shadow.shadowOffset = NSSize(width: 0, height: -1)
            shadow.set()
            NSColor.white.setFill()
            NSBezierPath(ovalIn: knob).fill()
            NSGraphicsContext.restoreGraphicsState()
            NSColor.black.withAlphaComponent(0.15).setStroke()
            let ring = NSBezierPath(ovalIn: knob.insetBy(dx: 0.25, dy: 0.25))
            ring.lineWidth = 0.5
            ring.stroke()
        }
    }

    private func pick(_ index: Int) {
        let clamped = min(max(index, 0), Self.stops.count - 1)
        let stop = Self.stops[clamped]
        guard stop != selected else { return }
        selected = stop
        onChange?(stop)
    }

    private func track(_ event: NSEvent) {
        let point = convert(event.locationInWindow, from: nil)
        pick(Int(((point.y - Self.inset) / pitch).rounded()))
    }

    // The slider owns every click and drag: none may pan the video, move or close the popup.
    override var mouseDownCanMoveWindow: Bool { false }
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
    override func mouseDown(with event: NSEvent) { track(event) }
    override func mouseDragged(with event: NSEvent) { track(event) }
    override func mouseUp(with event: NSEvent) {}

    override func scrollWheel(with event: NSEvent) {
        scrollDelta += event.scrollingDeltaY * (event.isDirectionInvertedFromDevice ? -1 : 1)
        let step: CGFloat = event.hasPreciseScrollingDeltas ? 12 : 1
        while abs(scrollDelta) >= step {
            pick(selectedIndex + (scrollDelta > 0 ? -1 : 1))
            scrollDelta -= scrollDelta > 0 ? step : -step
        }
    }

    override var acceptsFirstResponder: Bool { true }
    override func keyDown(with event: NSEvent) {
        switch event.keyCode {
        case 125: pick(selectedIndex + 1) // down
        case 126: pick(selectedIndex - 1) // up
        default: super.keyDown(with: event)
        }
    }

    override func viewDidChangeEffectiveAppearance() {
        super.viewDidChangeEffectiveAppearance()
        needsDisplay = true
    }

    override func accessibilityValue() -> Any? { selected.sliderLabel }
    override func accessibilityPerformIncrement() -> Bool { pick(selectedIndex + 1); return true }
    override func accessibilityPerformDecrement() -> Bool { pick(selectedIndex - 1); return true }
}

/// Confirm button of the mute menu: 12/600 white on `accent`, radius 7, height 26; darker on hover.
final class AccentButtonView: NSView {
    var onClick: (() -> Void)?
    var title: String {
        get { label.stringValue }
        set {
            label.stringValue = newValue
            setAccessibilityLabel(newValue)
        }
    }

    private let label = NSTextField(labelWithString: "")
    private var hovering = false {
        didSet { applyColors() }
    }

    init(title: String) {
        super.init(frame: .zero)
        translatesAutoresizingMaskIntoConstraints = false
        wantsLayer = true
        layer?.cornerRadius = 7
        label.font = .systemFont(ofSize: 12, weight: .semibold)
        label.textColor = .white
        label.alignment = .center
        label.lineBreakMode = .byTruncatingTail
        label.translatesAutoresizingMaskIntoConstraints = false
        addSubview(label)
        NSLayoutConstraint.activate([
            heightAnchor.constraint(equalToConstant: 26),
            label.leadingAnchor.constraint(equalTo: leadingAnchor, constant: 8),
            label.trailingAnchor.constraint(equalTo: trailingAnchor, constant: -8),
            label.centerYAnchor.constraint(equalTo: centerYAnchor),
        ])
        setAccessibilityElement(true)
        setAccessibilityRole(.button)
        self.title = title
        applyColors()
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) is not used") }

    override func updateTrackingAreas() {
        super.updateTrackingAreas()
        trackingAreas.forEach { removeTrackingArea($0) }
        addTrackingArea(NSTrackingArea(
            rect: bounds,
            options: [.mouseEnteredAndExited, .activeAlways, .inVisibleRect],
            owner: self,
            userInfo: nil
        ))
    }

    override func mouseEntered(with event: NSEvent) { hovering = true }
    override func mouseExited(with event: NSEvent) { hovering = false }
    override var mouseDownCanMoveWindow: Bool { false }
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
    override func mouseDown(with event: NSEvent) {}

    override func mouseUp(with event: NSEvent) {
        if bounds.contains(convert(event.locationInWindow, from: nil)) { onClick?() }
    }

    override func accessibilityPerformPress() -> Bool {
        onClick?()
        return true
    }

    override func viewDidChangeEffectiveAppearance() {
        super.viewDidChangeEffectiveAppearance()
        applyColors()
    }

    private func applyColors() {
        let base = cgColor(Tokens.accent)
        layer?.backgroundColor = hovering
            ? (NSColor(cgColor: base)?.blended(withFraction: 0.15, of: .black)?.cgColor ?? base)
            : base
    }
}

/// Mute dropdown: 190 + 2 × 5 wide, radius 9, `menu`, ring `mainBorder`, shadow 0 10 24 rgba(0,0,0,.4).
/// Head „Haustür stummschalten“, the duration slider and „für 2 Stunden“ to confirm.
final class PopupMuteMenuView: NSView {
    var onPick: ((MutePreset) -> Void)?
    private let slider: MuteSliderView
    private let confirm: AccentButtonView
    private let stack = NSStackView()

    init(cameraName: String, selected: MutePreset) {
        slider = MuteSliderView(selected: selected)
        confirm = AccentButtonView(title: selected.buttonTitle)
        super.init(frame: .zero)
        translatesAutoresizingMaskIntoConstraints = false
        wantsLayer = true
        layer?.cornerRadius = 9
        layer?.masksToBounds = false
        layer?.borderWidth = 1
        layer?.shadowColor = NSColor.black.cgColor
        layer?.shadowOpacity = 0.4
        layer?.shadowRadius = 12
        layer?.shadowOffset = CGSize(width: 0, height: -10)

        stack.orientation = .vertical
        stack.alignment = .leading
        stack.spacing = 4
        stack.edgeInsets = NSEdgeInsets(top: 5, left: 5, bottom: 7, right: 5)
        stack.translatesAutoresizingMaskIntoConstraints = false
        addSubview(stack)
        NSLayoutConstraint.activate([
            stack.leadingAnchor.constraint(equalTo: leadingAnchor),
            stack.trailingAnchor.constraint(equalTo: trailingAnchor),
            stack.topAnchor.constraint(equalTo: topAnchor),
            stack.bottomAnchor.constraint(equalTo: bottomAnchor),
        ])

        let header = PaddedLabel(text: "\(cameraName) stummschalten", size: 11, weight: .semibold, color: Tokens.muted)
        stack.addArrangedSubview(header)
        header.widthAnchor.constraint(equalToConstant: 190).isActive = true
        stack.addArrangedSubview(slider)
        slider.widthAnchor.constraint(equalToConstant: 182).isActive = true
        stack.setCustomSpacing(6, after: slider)
        stack.addArrangedSubview(confirm)
        confirm.widthAnchor.constraint(equalToConstant: 190).isActive = true

        slider.onChange = { [weak self] preset in self?.confirm.title = preset.buttonTitle }
        confirm.onClick = { [weak self] in
            guard let self else { return }
            self.onPick?(self.slider.selected)
        }

        setAccessibilityElement(true)
        setAccessibilityRole(.menu)
        setAccessibilityLabel("\(cameraName) stummschalten")
        applyColors()
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) is not used") }

    // A click between the rows neither reaches the video nor moves the popup.
    override var mouseDownCanMoveWindow: Bool { false }
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
    override func mouseDown(with event: NSEvent) {}

    /// Fits into a popup `height` (stacked popups shrink to 160 pt): sets the slider pitch and
    /// returns the menu top below the popup top (`MuteMenuLayout`).
    func fit(popupHeight height: CGFloat) -> CGFloat {
        layoutSubtreeIfNeeded()
        let stops = MuteSliderView.stops.count
        let fixed = fittingSize.height - slider.pitch * CGFloat(stops - 1)
        let fit = MuteMenuLayout.fit(height: height, fixedHeight: fixed, stops: stops)
        slider.pitch = fit.pitch
        return fit.top
    }

    override func viewDidChangeEffectiveAppearance() {
        super.viewDidChangeEffectiveAppearance()
        applyColors()
    }

    private func applyColors() {
        layer?.backgroundColor = cgColor(Tokens.menu)
        layer?.borderColor = cgColor(Tokens.mainBorder)
    }
}

/// Bottom pill: padding 6, gap 8, `pill`, ring `pillRing`, shadow 0 6 18 rgba(0,0,0,.3).
final class ActionPillView: NSView {
    var onAction: ((CameraAction, CircleIconButton) -> Void)?
    private var buttons: [(button: CircleIconButton, action: CameraAction)] = []

    /// `leadingViews` (Ansage abspielen, Sprechen, Kameraton) come before the user's buttons.
    init(actions: [CameraAction], leadingViews: [NSView] = []) {
        super.init(frame: .zero)
        translatesAutoresizingMaskIntoConstraints = false
        wantsLayer = true
        layer?.masksToBounds = false
        layer?.borderWidth = 1
        layer?.shadowColor = NSColor.black.cgColor
        layer?.shadowOpacity = 0.3
        layer?.shadowRadius = 9
        layer?.shadowOffset = CGSize(width: 0, height: -6)

        let stack = NSStackView()
        stack.orientation = .horizontal
        stack.spacing = 8
        stack.edgeInsets = NSEdgeInsets(top: 6, left: 6, bottom: 6, right: 6)
        stack.translatesAutoresizingMaskIntoConstraints = false
        addSubview(stack)
        NSLayoutConstraint.activate([
            stack.leadingAnchor.constraint(equalTo: leadingAnchor),
            stack.trailingAnchor.constraint(equalTo: trailingAnchor),
            stack.topAnchor.constraint(equalTo: topAnchor),
            stack.bottomAnchor.constraint(equalTo: bottomAnchor),
        ])

        for view in leadingViews {
            stack.addArrangedSubview(view)
        }
        for action in actions.prefix(WebhookMapping.maxActions) {
            let button = CircleIconButton(
                icon: action.icon.templateIcon,
                iconSize: 16,
                diameter: 34,
                fill: Tokens.pillBtn,
                tint: Tokens.pillFg,
                label: action.trimmedTitle
            )
            button.target = self
            button.action = #selector(tapped(_:))
            stack.addArrangedSubview(button)
            buttons.append((button, action))
        }
        applyColors()
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) is not used") }

    override func layout() {
        super.layout()
        layer?.cornerRadius = bounds.height / 2
    }

    override func viewDidChangeEffectiveAppearance() {
        super.viewDidChangeEffectiveAppearance()
        applyColors()
    }

    @objc private func tapped(_ sender: NSButton) {
        guard let entry = buttons.first(where: { $0.button === sender }) else { return }
        onAction?(entry.action, entry.button)
    }

    private func applyColors() {
        layer?.backgroundColor = cgColor(Tokens.pill)
        layer?.borderColor = cgColor(Tokens.pillRing)
    }
}
