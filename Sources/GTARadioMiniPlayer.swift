import AppKit
import SwiftUI

@MainActor
final class GTARadioMiniPlayer: NSPanel, NSWindowDelegate {
    private enum Edge { case left, right }
    private static let frameKey = "VIOnDemandMiniPlayerFrameV3"
    static let defaultOpacity = 1.0
    static let defaultStowedOpacity = 0.01
    // The artwork fills this part of the full video in the reference frame.
    private static let artworkWidthFraction: CGFloat = 223.0 / 710.0
    private static let artworkCenter = NSPoint(x: 354.0 / 710.0, y: 233.0 / 400.0)
    private static let aspect: CGFloat = 16 / 9
    private static let minimum = NSSize(width: 356, height: 200.25)

    static var preferredVideoSize: NSSize {
        let saved = AppData.string(forKey: frameKey).map(NSRectFromString)
        let width = max(minimum.width, saved?.width ?? minimum.width)
        return NSSize(width: width, height: ceil(width / aspect))
    }

    let videoHost = NSView()
    var expandedVideoSize: NSSize { positionRestored ? videoHost.bounds.size : Self.preferredVideoSize }
    var onToggle: (() -> Void)?
    var playing = false { didSet { if playing != oldValue { updateButtons() } } }
    private let surface = Surface()
    private let playbackButton = NSButton()
    private let stowButton = NSButton()
    private let dragHandle = NSButton()
    let edgeHandle = OnDemandEdgeHandle()
    private lazy var restorePanel = makeRestorePanel()
    private var edgeErrorDismissal: Task<Void, Never>?
    private var positionRestored = false
    private var expandedFrame: NSRect?
    private var stowedEdge: Edge?
    private var dragOffset: NSPoint?
    private var edgeHandleCenterY: CGFloat?
    private var hovered = false
    private(set) var isArtworkCrop = false
    private var expandedOpacity = GTARadioMiniPlayer.defaultOpacity
    private var stowedOpacity = GTARadioMiniPlayer.defaultStowedOpacity

    override var canBecomeKey: Bool { false }
    override var canBecomeMain: Bool { false }

    override var alphaValue: CGFloat {
        didSet {
            let transparent = alphaValue <= 0
            let passThrough = transparent || isArtworkCrop
            if ignoresMouseEvents != passThrough { ignoresMouseEvents = passThrough }
            if passThrough { hideControls() }
            if (oldValue <= 0) != transparent {
                onVideoVisibilityChange?()
            }
        }
    }

    var onVideoVisibilityChange: (() -> Void)?

    init() {
        // The titled frame supplies AppKit's live resize regions and cursors.
        // Full-size content and a transparent hidden titlebar cover the entire frame.
        super.init(contentRect: NSRect(origin: .zero, size: Self.minimum),
                   styleMask: [.titled, .fullSizeContentView, .resizable, .nonactivatingPanel],
                   backing: .buffered, defer: false)
        identifier = NSUserInterfaceItemIdentifier("vi-on-demand-mini-player")
        titleVisibility = .hidden
        titlebarAppearsTransparent = true
        titlebarSeparatorStyle = .none
        standardWindowButton(.closeButton)?.isHidden = true
        standardWindowButton(.miniaturizeButton)?.isHidden = true
        standardWindowButton(.zoomButton)?.isHidden = true
        setFrame(NSRect(origin: .zero, size: Self.minimum), display: false)
        isMovable = false
        isFloatingPanel = true
        level = .floating
        hidesOnDeactivate = false
        hasShadow = true
        isOpaque = false
        backgroundColor = .clear
        isReleasedWhenClosed = false
        collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .ignoresCycle]
        contentMinSize = Self.minimum
        contentAspectRatio = NSSize(width: 16, height: 9)
        delegate = self
        contentView = surface
        surface.wantsLayer = true
        surface.layer?.backgroundColor = NSColor.black.cgColor
        surface.layer?.cornerRadius = 10
        surface.layer?.masksToBounds = true
        surface.addSubview(videoHost)
        videoHost.frame = surface.bounds
        videoHost.autoresizingMask = [.width, .height]
        surface.onHover = { [weak self] inside in self?.setHovered(inside) }

        configure(playbackButton, action: #selector(toggle))
        configure(stowButton, action: #selector(stowFromButton))
        configure(dragHandle, action: nil)
        setImage("line.3.horizontal", label: "Drag to move Mini Player", on: dragHandle)
        for button in [playbackButton, stowButton, dragHandle] {
            button.wantsLayer = true
            button.layer?.cornerRadius = 13
            button.layer?.backgroundColor = NSColor.black.withAlphaComponent(0.65).cgColor
            button.isHidden = true
            button.alphaValue = 0
            surface.addSubview(button)
        }
        positionControls()
        updateButtons()
        NotificationCenter.default.addObserver(self, selector: #selector(screensChanged),
            name: NSApplication.didChangeScreenParametersNotification, object: nil)
    }

    func setOpacity(expanded: Double, stowed: Double) {
        expandedOpacity = min(max(expanded, 0), 1)
        stowedOpacity = min(max(stowed, 0), 1)
        applyOpacity()
    }

    private func applyOpacity() {
        let opacity = isArtworkCrop ? stowedOpacity : expandedOpacity
        let passThrough = opacity == 0 || isArtworkCrop
        if alphaValue != opacity { alphaValue = opacity }
        if ignoresMouseEvents != passThrough { ignoresMouseEvents = passThrough }
        if passThrough { hideControls() }
    }

    func present(on preferredScreen: NSScreen?, compact: Bool) {
        if edgeErrorDismissal != nil { dismiss() }
        if !positionRestored {
            if let saved = AppData.string(forKey: Self.frameKey) {
                setFrame(NSRectFromString(saved), display: false)
            } else if let area = (preferredScreen ?? NSScreen.main)?.visibleFrame {
                setFrameOrigin(NSPoint(x: area.maxX - frame.width - 16, y: area.maxY - frame.height - 36))
            }
            positionRestored = true
        }
        fitOnScreen(fallback: preferredScreen)
        if compact, expandedFrame == nil,
           let area = (screen ?? preferredScreen ?? NSScreen.main)?.visibleFrame {
            stow(nearestEdge(in: area), in: area, dimmed: true)
        }
        applyOpacity()
        orderFrontRegardless()
        if isArtworkCrop {
            restorePanel.orderFrontRegardless()
            restorePanel.updateHandleVisibility()
        }
    }

    func showEdgeErrorIfDocked() -> Bool {
        guard isArtworkCrop, restorePanel.isVisible else { return false }
        orderOut(nil)
        edgeErrorDismissal?.cancel()
        edgeErrorDismissal = Task { [weak self] in
            do { try await Task.sleep(for: .seconds(3)) } catch { return }
            self?.dismiss()
        }
        return true
    }

    func dismiss() {
        edgeErrorDismissal?.cancel()
        edgeErrorDismissal = nil
        dragOffset = nil
        let restore = expandedFrame
        expandedFrame = nil
        stowedEdge = nil
        hideRestorePanel()
        hideControls()
        orderOut(nil)
        isArtworkCrop = false
        applyOpacity()
        if let restore { restoreFullVideo(in: restore) }
    }

    func windowWillStartLiveResize(_ notification: Notification) {
        expandedFrame = nil
        stowedEdge = nil
        hideControls()
    }
    func windowDidEndLiveResize(_ notification: Notification) {
        positionControls()
        saveFrame()
    }
    override func sendEvent(_ event: NSEvent) {
        let mouse = NSEvent.mouseLocation
        switch event.type {
        case .leftMouseDown where !dragHandle.isHidden &&
            dragHandle.frame.contains(surface.convert(event.locationInWindow, from: nil)):
            expandedFrame = nil
            stowedEdge = nil
            dragOffset = NSPoint(x: mouse.x - frame.minX, y: mouse.y - frame.minY)
            hideControls()
        case .leftMouseDragged:
            guard let offset = dragOffset else { super.sendEvent(event); return }
            setFrameOrigin(NSPoint(x: mouse.x - offset.x, y: mouse.y - offset.y))
        case .leftMouseUp where dragOffset != nil:
            dragOffset = nil
            finishDrag(at: mouse)
        default:
            super.sendEvent(event)
        }
    }

    private func finishDrag(at cursor: NSPoint) {
        guard let area = screen?.visibleFrame else { return }
        if abs(cursor.x - area.minX) <= 12 || frame.minX <= area.minX + 6 {
            stow(.left, in: area)
        } else if abs(cursor.x - area.maxX) <= 12 || frame.maxX >= area.maxX - 6 {
            stow(.right, in: area)
        } else {
            saveFrame()
        }
    }

    private func saveFrame(at target: NSRect? = nil) {
        guard isVisible, expandedFrame == nil else { return }
        AppData.set(NSStringFromRect(target ?? frame), forKey: Self.frameKey)
    }

    private func nearestEdge(in area: NSRect) -> Edge {
        frame.midX < area.midX ? .left : .right
    }

    @objc private func stowFromButton() {
        guard let area = screen?.visibleFrame else { return }
        if expandedFrame != nil {
            restoreFromEdge()
        } else {
            stow(nearestEdge(in: area), in: area, dimmed: true)
        }
    }

    private func stow(_ edge: Edge, in area: NSRect, dimmed: Bool = false) {
        guard expandedFrame == nil else { return }
        let restore = fitted(frame, in: area)
        expandedFrame = restore
        stowedEdge = edge
        if dimmed {
            isArtworkCrop = true
            applyOpacity()
            showArtworkCrop(edge, in: area, from: restore)
        } else {
            animateOrigin(to: dockedFrame(edge, in: area, from: restore).origin)
            positionControls()
            updateButtons()
            stowButton.isHidden = false
            stowButton.alphaValue = 1
        }
    }

    @objc private func restoreFromEdge() {
        if edgeErrorDismissal != nil { dismiss(); return }
        guard let restore = expandedFrame else { return }
        let wasCropped = isArtworkCrop
        hideRestorePanel()
        expandedFrame = nil
        stowedEdge = nil
        isArtworkCrop = false
        if wasCropped {
            restoreFullVideo(in: restore)
            applyOpacity()
        } else {
            animateOrigin(to: restore.origin)
        }
        positionControls()
        updateButtons()
        saveFrame(at: restore)
    }

    private func showArtworkCrop(_ edge: Edge, in area: NSRect, from original: NSRect) {
        let size = videoHost.bounds.size
        let side = (size.width * Self.artworkWidthFraction).rounded()
        let centerY = edgeHandleCenterY ?? original.midY
        let crop = NSRect(x: edge == .left ? area.minX : area.maxX - side,
                          y: min(max(centerY - side / 2, area.minY), area.maxY - side),
                          width: side, height: side)
        // The outer surface clips the view. WebKit keeps its full-size viewport.
        videoHost.autoresizingMask = []
        videoHost.frame = NSRect(x: side / 2 - size.width * Self.artworkCenter.x,
                                 y: side / 2 - size.height * Self.artworkCenter.y,
                                 width: size.width, height: size.height)
        contentAspectRatio = .zero
        contentMinSize = NSSize(width: 1, height: 1)
        setFrame(crop, display: true)
        showRestorePanel(edge, in: area, alignedWith: crop)
    }

    private func restoreFullVideo(in frame: NSRect) {
        contentMinSize = Self.minimum
        contentAspectRatio = NSSize(width: 16, height: 9)
        setFrame(frame, display: false)
        videoHost.frame = surface.bounds
        videoHost.autoresizingMask = [.width, .height]
    }

    private func makeRestorePanel() -> RestorePanel {
        let size = OnDemandEdgeHandle.size
        let panel = RestorePanel(contentRect: NSRect(origin: .zero, size: size),
                            styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
        panel.identifier = NSUserInterfaceItemIdentifier("vi-on-demand-mini-player-restore")
        panel.isFloatingPanel = true
        panel.level = .floating
        panel.collectionBehavior = collectionBehavior
        panel.hidesOnDeactivate = false
        panel.isOpaque = false
        panel.backgroundColor = .clear
        panel.hasShadow = true
        panel.onClick = { [weak self] in self?.restoreFromEdge() }
        panel.onDrag = { [weak self] delta in self?.moveRestoreHandle(by: delta) }
        NotificationCenter.default.addObserver(panel, selector: #selector(RestorePanel.handleOcclusionChanged),
            name: NSWindow.didChangeOcclusionStateNotification, object: panel)
        let hosting = RestoreHandleHosting(rootView: OnDemandEdgeHandleView(handle: edgeHandle) { [weak self] in
            self?.restoreFromEdge()
        })
        hosting.onHover = { [weak self] in self?.edgeHandle.setHovered($0) }
        panel.contentView = hosting
        panel.onVisibility = { [weak self] visible in
            guard let self else { return }
            let id = (restorePanel.screen?.deviceDescription[NSDeviceDescriptionKey("NSScreenNumber")] as? NSNumber)?.uint32Value
            edgeHandle.setVisible(visible, displayID: id)
        }
        NSWorkspace.shared.notificationCenter.addObserver(self, selector: #selector(edgeMotionSettingsChanged),
            name: NSWorkspace.accessibilityDisplayOptionsDidChangeNotification, object: nil)
        return panel
    }

    @objc private func edgeMotionSettingsChanged() { edgeHandle.motionSettingsChanged() }

    private func showRestorePanel(_ edge: Edge, in area: NSRect, alignedWith original: NSRect) {
        let size = OnDemandEdgeHandle.size
        let x = edge == .left ? area.minX + 3 : area.maxX - size.width - 3
        let centerY = edgeHandleCenterY ?? original.midY
        let y = min(max(centerY - size.height / 2, area.minY), area.maxY - size.height)
        edgeHandle.leftEdge = edge == .left
        restorePanel.setFrameOrigin(NSPoint(x: x, y: y))
        restorePanel.orderFrontRegardless()
        restorePanel.updateHandleVisibility()
    }

    private func moveRestoreHandle(by delta: CGFloat) {
        guard isArtworkCrop, let area = restorePanel.screen?.visibleFrame else { return }
        let handleFrame = restorePanel.frame
        let y = min(max(handleFrame.minY + delta, area.minY), area.maxY - handleFrame.height)
        let centerY = y + handleFrame.height / 2
        edgeHandleCenterY = centerY
        restorePanel.setFrameOrigin(NSPoint(x: handleFrame.minX, y: y))

        if var restore = expandedFrame {
            restore.origin.y = centerY - restore.height / 2
            expandedFrame = fitted(restore, in: area)
        }

        let cropY = min(max(centerY - frame.height / 2, area.minY), area.maxY - frame.height)
        setFrameOrigin(NSPoint(x: frame.minX, y: cropY))
    }

    private func hideRestorePanel() {
        restorePanel.orderOut(nil)
        edgeHandle.setVisible(false)
    }

    private final class RestoreHandleHosting: NSHostingView<OnDemandEdgeHandleView> {
        var onHover: ((Bool) -> Void)?
        private var tracking: NSTrackingArea?

        override func updateTrackingAreas() {
            super.updateTrackingAreas()
            if let tracking { removeTrackingArea(tracking) }
            let area = NSTrackingArea(rect: .zero, options: [.activeAlways, .mouseEnteredAndExited, .inVisibleRect],
                                      owner: self, userInfo: nil)
            addTrackingArea(area)
            tracking = area
        }

        override func mouseEntered(with event: NSEvent) { onHover?(true) }
        override func mouseExited(with event: NSEvent) { onHover?(false) }
    }

    private final class RestorePanel: NSPanel {
        var onVisibility: ((Bool) -> Void)?
        var onClick: (() -> Void)?
        var onDrag: ((CGFloat) -> Void)?
        private var pressLocation: NSPoint?
        private var lastDragY: CGFloat?
        override var canBecomeKey: Bool { false }
        override var acceptsFirstResponder: Bool { false }

        override func sendEvent(_ event: NSEvent) {
            let mouse = NSEvent.mouseLocation
            switch event.type {
            case .leftMouseDown:
                pressLocation = mouse
                lastDragY = nil
            case .leftMouseDragged:
                guard let pressLocation else { return }
                if let lastDragY {
                    onDrag?(mouse.y - lastDragY)
                } else {
                    guard hypot(mouse.x - pressLocation.x, mouse.y - pressLocation.y) >= 4 else { return }
                    onDrag?(mouse.y - pressLocation.y)
                }
                lastDragY = mouse.y
            case .leftMouseUp:
                let wasClick = pressLocation != nil && lastDragY == nil
                pressLocation = nil
                lastDragY = nil
                if wasClick { onClick?() }
            default:
                super.sendEvent(event)
            }
        }

        @objc func handleOcclusionChanged() { updateHandleVisibility() }

        func updateHandleVisibility() { onVisibility?(isVisible && occlusionState.contains(.visible)) }
    }

    private func animateOrigin(to origin: NSPoint) {
        let destination = NSRect(origin: origin, size: frame.size)
        NSAnimationContext.runAnimationGroup { context in
            context.duration = 0.25
            animator().setFrame(destination, display: true)
        }
    }

    private func dockedFrame(_ edge: Edge, in area: NSRect, from original: NSRect) -> NSRect {
        var result = original
        result.origin.x = edge == .left ? area.minX : area.maxX - original.width
        return result
    }

    @objc private func screensChanged() { fitOnScreen(fallback: NSScreen.main) }

    private func fitOnScreen(fallback: NSScreen?) {
        let original = expandedFrame ?? frame
        let center = NSPoint(x: original.midX, y: original.midY)
        guard let area = (NSScreen.screens.first { $0.frame.contains(center) } ?? fallback ?? NSScreen.main)?.visibleFrame else { return }
        let target = fitted(original, in: area)
        if let edge = stowedEdge {
            expandedFrame = target
            if isArtworkCrop {
                showArtworkCrop(edge, in: area, from: target)
            } else {
                setFrame(dockedFrame(edge, in: area, from: target), display: isVisible)
            }
        } else {
            setFrame(target, display: isVisible)
        }
    }

    private func fitted(_ original: NSRect, in area: NSRect) -> NSRect {
        let width = max(Self.minimum.width, min(original.width, area.width, area.height * Self.aspect))
        let height = width / Self.aspect
        return NSRect(x: max(area.minX, min(original.minX, area.maxX - width)),
                      y: max(area.minY, min(original.minY, area.maxY - height)), width: width, height: height)
    }

    private var hoverButtons: [NSButton] { [playbackButton, dragHandle, stowButton] }

    private func setHovered(_ inside: Bool) {
        guard !ignoresMouseEvents, !inLiveResize, dragOffset == nil else { return }
        hovered = inside
        if inside {
            updateButtons()
            positionControls()
            for button in hoverButtons { button.isHidden = false }
        }
        NSAnimationContext.runAnimationGroup { context in
            context.duration = 0.15
            for button in hoverButtons {
                let pinned = !ignoresMouseEvents && button === stowButton && stowedEdge != nil
                button.animator().alphaValue = inside || pinned ? 1 : 0
            }
        } completionHandler: { [weak self] in
            Task { @MainActor in
                guard let self, !self.hovered else { return }
                self.hideControls()
            }
        }
    }

    private func hideControls() {
        hovered = false
        for button in hoverButtons {
            let pinned = !ignoresMouseEvents && button === stowButton && stowedEdge != nil
            button.isHidden = !pinned
            button.alphaValue = pinned ? 1 : 0
        }
    }

    private func positionControls() {
        let y = surface.bounds.height - 34
        playbackButton.frame = NSRect(x: 9, y: y, width: 26, height: 26)
        stowButton.frame = NSRect(x: stowedEdge == .left ? 42 : surface.bounds.width - 35, y: y, width: 26, height: 26)
        dragHandle.frame = NSRect(x: (surface.bounds.width - 34) / 2, y: y, width: 34, height: 26)
    }

    private func configure(_ button: NSButton, action: Selector?) {
        button.isBordered = false
        button.imagePosition = .imageOnly
        button.contentTintColor = .white
        button.target = self
        button.action = action
    }

    private func updateButtons() {
        setImage(playing ? "pause.fill" : "play.fill", label: playing ? "Pause" : "Play", on: playbackButton)
        if let edge = stowedEdge {
            setImage(edge == .left ? "chevron.right" : "chevron.left", label: "Restore Mini Player position", on: stowButton)
            return
        }
        let left = screen.map { nearestEdge(in: $0.visibleFrame) == .left } ?? false
        setImage(left ? "chevron.left" : "chevron.right", label: "Stow Mini Player", on: stowButton)
    }

    private func setImage(_ symbol: String, label: String, on button: NSButton) {
        button.image = NSImage(systemSymbolName: symbol, accessibilityDescription: label)
        button.setAccessibilityLabel(label)
        button.toolTip = label
    }

    @objc private func toggle() { onToggle?() }

    private final class Surface: NSView {
        var onHover: ((Bool) -> Void)?
        private var tracking: NSTrackingArea?

        override func updateTrackingAreas() {
            super.updateTrackingAreas()
            if let tracking { removeTrackingArea(tracking) }
            let area = NSTrackingArea(rect: .zero, options: [.mouseEnteredAndExited, .activeAlways, .inVisibleRect],
                                      owner: self, userInfo: nil)
            addTrackingArea(area)
            tracking = area
        }

        override func mouseEntered(with event: NSEvent) { onHover?(true) }
        override func mouseExited(with event: NSEvent) { onHover?(false) }
    }
}
