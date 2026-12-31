import AppKit

@MainActor
private final class DogCanvas: NSView {
    var artwork: TypingArtwork? {
        didSet { invalidateFrame() }
    }
    private var pose = TypingPlayback.Pose.idle
    private var motion = TypingBodyMotion()
    private var paperFrame: CGImage?
    private var paperOpacity: CGFloat = 1
    private var frameBuffer: CGContext?
    private var renderedFrame: CGImage?
    var onMove: (() -> Void)?
    var onPet: ((Bool) -> Void)?
    var paperHeadBounds: (() -> CGRect?)?
    var onPointerMove: (() -> Void)?
    var makeMenu: (() -> NSMenu)?
    private var pointerTracking: NSTrackingArea?
    private var pressPoint: NSPoint?
    private var initialOrigin = NSPoint.zero
    private var dragging = false
    private var petting = false

    override var isOpaque: Bool { false }
    override var isFlipped: Bool { true }
    override var mouseDownCanMoveWindow: Bool { false }
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }

    override func updateTrackingAreas() {
        super.updateTrackingAreas()
        if let pointerTracking { removeTrackingArea(pointerTracking) }
        let area = NSTrackingArea(rect: .zero, options: [.mouseMoved, .activeAlways, .inVisibleRect],
                                  owner: self, userInfo: nil)
        addTrackingArea(area)
        pointerTracking = area
    }

    override func mouseMoved(with event: NSEvent) { onPointerMove?() }

    override func draw(_ dirtyRect: NSRect) {
        guard let context = NSGraphicsContext.current?.cgContext, let frame = renderFrame() else { return }
        context.saveGState()
        defer { context.restoreGState() }
        // Copy the already composited frame, including fully transparent pixels at the old silhouette.
        context.setBlendMode(.copy)
        context.translateBy(x: bounds.minX, y: bounds.maxY)
        context.scaleBy(x: 1, y: -1)
        context.draw(frame, in: CGRect(origin: .zero, size: bounds.size))
    }

    private func renderFrame() -> CGImage? {
        guard let artwork, !bounds.isEmpty else { return nil }
        let pixelSize = convertToBacking(bounds).size
        let width = Int(pixelSize.width.rounded(.up))
        let height = Int(pixelSize.height.rounded(.up))
        if frameBuffer?.width != width || frameBuffer?.height != height {
            frameBuffer = CGContext(data: nil, width: width, height: height,
                                    bitsPerComponent: 8, bytesPerRow: 0,
                                    space: CGColorSpace(name: CGColorSpace.sRGB)!,
                                    bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)
            renderedFrame = nil
        }
        if let renderedFrame { return renderedFrame }
        guard let context = frameBuffer else { return nil }

        // AppKit may repaint only part of the transparent window. Compose all layers on a full canvas first.
        let frameBounds = CGRect(x: 0, y: 0, width: width, height: height)
        context.clear(frameBounds)
        context.saveGState()
        context.translateBy(x: 0, y: frameBounds.height)
        context.scaleBy(x: 1, y: -1)
        context.interpolationQuality = .high
        if let paperFrame {
            context.translateBy(x: 0, y: frameBounds.height)
            context.scaleBy(x: 1, y: -1)
            context.draw(paperFrame, in: frameBounds)
        } else {
            artwork.draw(in: frameBounds, context: context, pose: pose, motion: motion,
                         paperOpacity: paperOpacity)
        }
        context.restoreGState()
        renderedFrame = context.makeImage()
        return renderedFrame
    }

    private func invalidateFrame() {
        renderedFrame = nil
        needsDisplay = true
    }

    func update(pose: TypingPlayback.Pose, motion: TypingBodyMotion, paperFrame: CGImage?,
                paperOpacity: CGFloat, status: String) {
        if accessibilityValue() as? String != status { setAccessibilityValue(status) }
        guard self.pose != pose || self.motion != motion || self.paperFrame !== paperFrame
            || self.paperOpacity != paperOpacity else { return }
        self.pose = pose
        self.motion = motion
        self.paperFrame = paperFrame
        self.paperOpacity = paperOpacity
        invalidateFrame()
    }

    override func menu(for event: NSEvent) -> NSMenu? { makeMenu?() }

    override func mouseDown(with event: NSEvent) {
        guard let window else { return }
        let point = convert(event.locationInWindow, from: nil)
        let artworkPoint = CGPoint(x: point.x * TypingArtwork.size.width / bounds.width,
                                   y: point.y * TypingArtwork.size.height / bounds.height)
        let face = CGRect(x: 318, y: 20, width: 277, height: 298)
        if paperHeadBounds?()?.contains(artworkPoint) ?? face.contains(artworkPoint.applying(motion.face.inverted())) {
            petting = true
            onPet?(true)
        } else {
            pressPoint = NSEvent.mouseLocation
            initialOrigin = window.frame.origin
            dragging = false
        }
    }

    override func mouseDragged(with event: NSEvent) {
        guard let start = pressPoint, let window else { return }
        let point = NSEvent.mouseLocation
        let dx = point.x - start.x
        let dy = point.y - start.y
        if !dragging && hypot(dx, dy) < 4 { return }
        dragging = true
        window.setFrameOrigin(NSPoint(x: initialOrigin.x + dx, y: initialOrigin.y + dy))
    }

    override func mouseUp(with event: NSEvent) {
        if petting {
            petting = false
            onPet?(false)
        }
        if dragging { onMove?() }
        pressPoint = nil
        dragging = false
    }
}

@MainActor
final class PetController: NSObject, NSApplicationDelegate, NSMenuDelegate {
    private enum PetSize: Int, CaseIterable {
        case small = 160
        case medium = 195
        case large = 230

        init(savedWidth: Int) {
            switch savedWidth {
            case 245: self = .medium
            case 280: self = .large
            default: self = Self(rawValue: savedWidth) ?? .small
            }
        }

        var title: String {
            switch self {
            case .small: "小"
            case .medium: "中"
            case .large: "大"
            }
        }

        var dimensions: NSSize {
            let width = CGFloat(rawValue)
            return NSSize(width: width, height: width * TypingArtwork.size.height / TypingArtwork.size.width)
        }
    }

    private let canvas = DogCanvas()
    private let positionKey = "petWindowOrigin"
    private let passThroughKey = "ignoresMouseEvents"
    private let sizeKey = "petWindowWidth"
    private var petSize = PetSize.small
    private var size: NSSize { petSize.dimensions }
    private var panel: NSPanel!
    private var statusItem: NSStatusItem!
    private var homePosition: NSPoint?
    private var timer: Timer?
    private var restTimer: Timer?
    private var lastActivity = ProcessInfo.processInfo.systemUptime
    private var blinkAt = -1.0
    private var resting = false
    private var playback = TypingPlayback()
    private var paper: PaperPlay?
    private var paperQueuedUntil: Double?
    private var mouseMonitor: Any?
    private var lastPointer: CGPoint?
    private var pointer = DeskPointer()
    private var pointerGaze = CGPoint.zero
    private var demoMouseAt: Double?
    private var petting = false
    private var demoPetUntil = 0.0
    private var motion = TypingBodyMotion()
    private var lastTick = 0.0
    private var lastInputStatus: TypingInputStatus?
    private var receivedLiveStroke = false
    private var receivedLiveChord = false
    private let buildLabel: String = {
        let version = Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "–"
        let build = Bundle.main.object(forInfoDictionaryKey: "CFBundleVersion") as? String ?? "–"
        return "KeyDog \(version)（构建 \(build)）"
    }()
    private lazy var input = TypingInput { [weak self] key, isDown in self?.keyChanged(key, isDown: isDown) }
    private lazy var tryout = KeyboardTryout { [weak self] key, isDown in
        self?.keyChanged(key, isDown: isDown, isLocal: true)
    }
    private lazy var keyboardNotice = KeyboardNotice(
        openSettings: { [weak self] in self?.requestInput() },
        retry: { [weak self] in self?.retryInput() },
        tryout: { [weak self] in self?.showTryout() })

    func applicationDidFinishLaunching(_ notification: Notification) {
        NSApp.setActivationPolicy(.accessory)
        let savedWidth = UserDefaults.standard.integer(forKey: sizeKey)
        let previousSizeScale = [210, 245, 280].contains(savedWidth)
        petSize = PetSize(savedWidth: savedWidth)
        guard let artwork = TypingArtwork() else {
            let alert = NSAlert()
            alert.messageText = "KeyDog 的动画素材不完整"
            alert.informativeText = "请重新构建或重新打开完整的 KeyDog.app。"
            alert.runModal()
            NSApp.terminate(nil)
            return
        }
        panel = NSPanel(contentRect: NSRect(origin: .zero, size: size),
                        styleMask: [.borderless, .nonactivatingPanel],
                        backing: .buffered, defer: false)
        panel.title = "KeyDog"
        panel.isOpaque = false
        panel.backgroundColor = .clear
        panel.hasShadow = false
        panel.level = .floating
        panel.acceptsMouseMovedEvents = true
        panel.hidesOnDeactivate = false
        panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .ignoresCycle]
        panel.isReleasedWhenClosed = false
        panel.isFloatingPanel = true
        guard let paper = PaperPlay(artwork: artwork) else {
            let alert = NSAlert()
            alert.messageText = "KeyDog 的纸团素材不完整"
            alert.informativeText = "请重新解压完整的 KeyDog.app。"
            alert.runModal()
            NSApp.terminate(nil)
            return
        }
        self.paper = paper
        panel.ignoresMouseEvents = UserDefaults.standard.bool(forKey: passThroughKey)
        canvas.artwork = artwork
        canvas.onMove = { [weak self] in self?.finishMoving() }
        canvas.onPet = { [weak self] active in self?.pet(active) }
        canvas.paperHeadBounds = { [weak self] in
            self?.paper?.headBounds(at: ProcessInfo.processInfo.systemUptime)
        }
        canvas.onPointerMove = { [weak self] in self?.pointerOverPet() }
        canvas.makeMenu = { [weak self] in self?.makeMenu() ?? NSMenu() }
        canvas.setAccessibilityElement(true)
        canvas.setAccessibilityRole(.image)
        canvas.setAccessibilityLabel("KeyDog 桌面赤柴")
        canvas.setAccessibilityValue("待机")
        panel.contentView = canvas
        if let saved = UserDefaults.standard.string(forKey: positionKey) {
            let position = NSPointFromString(saved)
            let offset = previousSizeScale ? CGFloat(savedWidth) - size.width : 0
            homePosition = NSPoint(x: position.x + offset, y: position.y)
        }
        restorePosition()
        if previousSizeScale {
            UserDefaults.standard.set(petSize.rawValue, forKey: sizeKey)
            if homePosition != nil {
                homePosition = panel.frame.origin
                UserDefaults.standard.set(NSStringFromPoint(panel.frame.origin), forKey: positionKey)
            }
        }
        panel.orderFrontRegardless()

        statusItem = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)
        if let button = statusItem.button {
            if let icon = NSImage(systemSymbolName: "pawprint.fill", accessibilityDescription: "KeyDog") {
                icon.isTemplate = true
                button.image = icon
            } else {
                button.title = "狗"
            }
            button.toolTip = "KeyDog"
        }
        statusItem.menu = makeMenu()
        _ = input.start { [weak self] status in self?.updateInputStatus(status) }
        scheduleRest()
        lastPointer = NSEvent.mouseLocation
        mouseMonitor = NSEvent.addGlobalMonitorForEvents(matching: [
            .mouseMoved, .leftMouseDragged, .rightMouseDragged, .otherMouseDragged,
            .leftMouseDown, .rightMouseDown, .otherMouseDown,
            .leftMouseUp, .rightMouseUp, .otherMouseUp, .scrollWheel
        ]) { [weak self] event in
            MainActor.assumeIsolated { self?.mouseActivity(event) }
        }
        let workspace = NSWorkspace.shared.notificationCenter
        workspace.addObserver(self, selector: #selector(workspaceChanged(_:)),
                              name: NSWorkspace.didActivateApplicationNotification, object: nil)
        workspace.addObserver(self, selector: #selector(workspaceChanged(_:)),
                              name: NSWorkspace.didWakeNotification, object: nil)
    }

    func applicationDidChangeScreenParameters(_ notification: Notification) {
        if panel != nil { restorePosition() }
    }

    func applicationWillTerminate(_ notification: Notification) {
        NSWorkspace.shared.notificationCenter.removeObserver(self)
        if let mouseMonitor { NSEvent.removeMonitor(mouseMonitor) }
        timer?.invalidate()
        restTimer?.invalidate()
        tryout.close()
        input.stop()
    }

    private func makeMenu() -> NSMenu {
        let result = NSMenu()
        result.autoenablesItems = false
        result.delegate = self
        menuNeedsUpdate(result)
        return result
    }

    func menuNeedsUpdate(_ menu: NSMenu) {
        menu.removeAllItems()
        let status = refreshInput()
        let label = NSMenuItem(title: inputDescription(status), action: nil, keyEquivalent: "")
        label.isEnabled = false
        menu.addItem(label)
        switch status {
        case .permissionRequired:
            add("启用跨 App 按键…", #selector(requestInput), to: menu)
        case .listenerUnavailable, .listening:
            add("重新连接键盘", #selector(retryInput), to: menu)
        case .secureInput: break
        }
        if status == .permissionRequired || status == .listenerUnavailable {
            add("在这里试按键盘…", #selector(showTryout), to: menu)
        }
        add("键盘连接状态…", #selector(showKeyboardStatus), to: menu)
        menu.addItem(.separator())
        let play = add("玩纸团", #selector(playPaper), to: menu)
        play.isEnabled = !playback.isHoldingKey && paperQueuedUntil == nil
            && paper?.canStart(at: ProcessInfo.processInfo.systemUptime) == true
        add("摸摸头", #selector(demoPet), to: menu)
        add("演示双爪打字", #selector(demoBoth), to: menu)
        add("演示搭鼠标", #selector(demoMouse), to: menu)
        add("演示边拖边打字", #selector(demoMixed), to: menu).isEnabled = !playback.isHoldingKey
        menu.addItem(.separator())
        let sizes = NSMenu(title: "桌宠大小")
        sizes.autoenablesItems = false
        for option in PetSize.allCases {
            let item = add(option.title, #selector(changeSize(_:)), to: sizes)
            item.tag = option.rawValue
            item.state = option == petSize ? .on : .off
        }
        let sizing = NSMenuItem(title: "桌宠大小", action: nil, keyEquivalent: "")
        sizing.submenu = sizes
        menu.addItem(sizing)
        let pass = add("鼠标穿透", #selector(togglePassThrough), to: menu)
        pass.state = panel.ignoresMouseEvents ? .on : .off
        add("移回屏幕右下角", #selector(resetPosition), to: menu)
        menu.addItem(.separator())
        add("退出 KeyDog", #selector(quit), to: menu, key: "q")
    }

    @discardableResult
    private func add(_ title: String, _ action: Selector, to menu: NSMenu, key: String = "") -> NSMenuItem {
        let item = NSMenuItem(title: title, action: action, keyEquivalent: key)
        item.target = self
        menu.addItem(item)
        return item
    }

    private func inputDescription(_ status: TypingInputStatus) -> String {
        switch status {
        case .permissionRequired: return "跨 App 按键 · 等待输入监视授权"
        case .listenerUnavailable: return "跨 App 按键 · 已授权，监听还未连接"
        case .secureInput: return "跨 App 按键 · 安全输入期间暂停"
        case .listening:
            if receivedLiveChord { return "跨 App 按键 · 已收到双爪同按" }
            return receivedLiveStroke ? "跨 App 按键 · 已收到按键" : "跨 App 按键 · 监听中，等待按键"
        }
    }

    @discardableResult
    private func updateInputStatus(_ status: TypingInputStatus) -> TypingInputStatus {
        if status != .listening {
            receivedLiveStroke = false
            receivedLiveChord = false
        }
        lastInputStatus = status
        let description = inputDescription(status)
        if status == .listening || status == .secureInput { tryout.close() }
        keyboardNotice.update(status: status, anchor: panel.frame)
        statusItem.button?.toolTip = "KeyDog · \(description)"
        canvas.setAccessibilityHelp("\(buildLabel) · \(description)。按住头部可以摸头，拖动身体可以移动位置，右键打开菜单。")
        return status
    }

    @discardableResult
    private func refreshInput() -> TypingInputStatus {
        let status = input.refresh()
        if status != lastInputStatus { updateInputStatus(status) }
        return status
    }

    @objc nonisolated private func workspaceChanged(_ notification: Notification) {
        Task { @MainActor [weak self] in
            _ = self?.refreshInput()
        }
    }

    @objc private func requestInput() {
        keyboardNotice.dismiss()
        if updateInputStatus(input.requestAccessStatus()) == .permissionRequired {
            openInputSettings()
        }
    }

    @objc private func showTryout() {
        let status = refreshInput()
        guard status == .permissionRequired || status == .listenerUnavailable else { return }
        keyboardNotice.dismiss()
        tryout.show(near: panel.frame)
    }

    @objc private func retryInput() {
        // A new tap must earn its own live-input confirmation.
        receivedLiveStroke = false
        receivedLiveChord = false
        updateInputStatus(input.reconnect())
    }

    @objc private func showKeyboardStatus() {
        let status = refreshInput()
        let alert = NSAlert()
        alert.messageText = inputDescription(status)
        let app = "\n\n\(buildLabel)\n\(Bundle.main.bundleURL.path)"
        switch status {
        case .permissionRequired:
            alert.informativeText = "macOS 还没有给当前版本输入监控权限。若同名开关已开，点「在访达中显示」找到这份应用，在输入监控中用「＋」选择它。按系统提示重新打开后，在其他应用试按 A 和 P。" + app
            alert.addButton(withTitle: "打开输入监控")
            alert.addButton(withTitle: "在访达中显示")
            alert.addButton(withTitle: "关闭")
            switch alert.runModal() {
            case .alertFirstButtonReturn: requestInput()
            case .alertSecondButtonReturn:
                NSWorkspace.shared.activateFileViewerSelecting([Bundle.main.bundleURL])
            default: break
            }
        case .secureInput:
            alert.informativeText = "安全输入结束后会自动恢复监听。切到普通文本窗口再试按 A 或 P。" + app
            alert.addButton(withTitle: "关闭")
            _ = alert.runModal()
        case .listenerUnavailable, .listening:
            let info: String
            if status == .listenerUnavailable {
                info = "输入监控已授权，当前连接中断。点「重新连接」后在其他应用试按 A 和 P。"
            } else if receivedLiveStroke {
                info = "已收到其他应用中的按键。重新连接后将重新验证。"
            } else {
                info = "监听已启动。在其他应用的普通文稿中试按 A 和 P，然后回来查看。演示和本窗口试按不计入结果。"
            }
            alert.informativeText = info + app
            alert.addButton(withTitle: "关闭")
            alert.addButton(withTitle: "重新连接")
            if alert.runModal() == .alertSecondButtonReturn { retryInput() }
        }
    }

    @objc private func openInputSettings() {
        if let url = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_ListenEvent") {
            NSWorkspace.shared.open(url)
        }
    }

    @objc private func demoBoth() {
        let now = ProcessInfo.processInfo.systemUptime
        makeWayForInput(at: now)
        if playback.preview([.a, .p], at: now + 0.14) { startAnimation(at: now) }
    }

    @objc private func demoPet() {
        let now = ProcessInfo.processInfo.systemUptime
        makeWayForInput(at: now)
        demoPetUntil = now + 0.72
        startAnimation(at: now)
    }

    @objc private func demoMouse() {
        let now = ProcessInfo.processInfo.systemUptime
        makeWayForInput(at: now)
        demoMouseAt = now
        startAnimation(at: now)
    }

    @objc private func demoMixed() {
        guard !playback.isHoldingKey else { return }
        let now = ProcessInfo.processInfo.systemUptime
        makeWayForInput(at: now)
        demoMouseAt = now
        // Start on the keyboard while the mouse button is held, so that the
        // sample uses exactly the same route as mixed physical events.
        _ = playback.preview([.p], at: now + 0.94)
        startAnimation(at: now)
    }

    private func pet(_ active: Bool) {
        let now = ProcessInfo.processInfo.systemUptime
        if active {
            makeWayForInput(at: now)
            demoPetUntil = now + 0.32
        }
        petting = active
        startAnimation(at: now)
    }

    @objc private func playPaper() {
        let now = ProcessInfo.processInfo.systemUptime
        guard !playback.isHoldingKey, paperQueuedUntil == nil, paper?.canStart(at: now) == true else { return }
        demoMouseAt = nil
        pointer = DeskPointer()
        demoPetUntil = now
        paperQueuedUntil = now + 0.55
        startAnimation(at: now)
    }

    private func pointerOverPet() {
        lastPointer = NSEvent.mouseLocation
        if pointer.buttons == 0 { pointer = DeskPointer() }
        if resting { startAnimation(at: ProcessInfo.processInfo.systemUptime) }
    }

    private func mouseActivity(_ event: NSEvent) {
        let point = NSEvent.mouseLocation
        let now = ProcessInfo.processInfo.systemUptime
        let isDown = [.leftMouseDown, .rightMouseDown, .otherMouseDown].contains(event.type)
        let isUp = [.leftMouseUp, .rightMouseUp, .otherMouseUp].contains(event.type)
        let isScroll = event.type == .scrollWheel
        let isDrag = [.leftMouseDragged, .rightMouseDragged, .otherMouseDragged].contains(event.type)
        if isUp {
            lastPointer = point
            pointer.release(1 << event.buttonNumber, at: now)
            return
        }
        if !panel.ignoresMouseEvents && panel.frame.contains(point) && !isDrag {
            pointerOverPet()
            return
        }
        let previous = lastPointer ?? point
        let movement = CGPoint(x: point.x - previous.x, y: previous.y - point.y)
        if !isDown && !isScroll && hypot(movement.x, movement.y) < 1.25 { return }
        lastPointer = point
        guard !petting, now >= demoPetUntil else { return }
        // Ignore drags that began over the dog or while petting.
        if isDrag && pointer.buttons == 0 { return }
        if paper?.isActive(at: now) == true || paperQueuedUntil != nil {
            guard isDown else { return }
            makeWayForInput(at: now)
        }
        if isDown {
            pointer.press(1 << event.buttonNumber, at: now)
        } else if isScroll {
            let dx = event.scrollingDeltaX, dy = event.scrollingDeltaY
            let amount = Double(abs(dy) >= abs(dx) ? dy : dx)
            guard abs(amount) >= 0.1 else { return }
            let scale: Double = event.hasPreciseScrollingDeltas ? 8 : 1
            pointer.scroll((amount < 0 ? -1 : 1) * max(0.35, abs(amount) / scale), at: now)
        } else {
            pointer.move(by: movement, at: now)
        }
        demoMouseAt = nil
        if let screen = NSScreen.screens.first(where: { $0.frame.contains(point) }) {
            pointerGaze = CGPoint(x: (point.x - screen.frame.midX) * 2 / screen.frame.width,
                                  y: (screen.frame.midY - point.y) * 2 / screen.frame.height)
        }
        startAnimation(at: now)
    }

    private func makeWayForInput(at now: Double, keepPointer: Bool = false) {
        playback.cancelPreview(at: now)
        paperQueuedUntil = nil
        paper?.interrupt(at: now)
        demoMouseAt = nil
        demoPetUntil = 0
        if !keepPointer { pointer = DeskPointer() }
    }

    private func keyChanged(_ key: TypingKey, isDown: Bool, isLocal: Bool = false) {
        let now = ProcessInfo.processInfo.systemUptime
        if isDown {
            let landedChord = input.bothPawsActive && !receivedLiveChord
            if !isLocal, !receivedLiveStroke || landedChord,
               let front = NSWorkspace.shared.frontmostApplication?.processIdentifier,
               front != ProcessInfo.processInfo.processIdentifier {
                receivedLiveStroke = true
                if landedChord { receivedLiveChord = true }
                updateInputStatus(.listening)
            }
            let interrupted = paper?.isActive(at: now) == true
            pointer.beginTyping(at: now)
            makeWayForInput(at: now, keepPointer: true)
            motion.strike()
            let hold = motion.minimumKeyHold(interruptsPaper: interrupted, dragging: pointer.buttons != 0)
            playback.press(key, at: now, holdUntil: now + hold)
        } else {
            playback.release(key, at: now)
        }
        startAnimation(at: now)
    }

    private func scheduleRest() {
        guard restTimer == nil, !resting else { return }
        let next = Timer(timeInterval: Double.random(in: 3.9...6.7), target: self,
                         selector: #selector(restGesture), userInfo: nil, repeats: false)
        next.tolerance = 0.35
        RunLoop.main.add(next, forMode: .common)
        restTimer = next
    }

    @objc private func restGesture() {
        restTimer = nil
        guard timer == nil else { return }
        let now = ProcessInfo.processInfo.systemUptime
        resting = now - lastActivity >= 60
        blinkAt = now
        startAnimation(at: now, userAction: false)
    }

    private func startAnimation(at now: Double, userAction: Bool = true) {
        if userAction {
            lastActivity = now
            resting = false
            blinkAt = -1
        }
        guard timer == nil else { return }
        lastTick = now
        let animationTimer = Timer(timeInterval: 1.0 / 60, target: self,
                                   selector: #selector(updateAnimation), userInfo: nil, repeats: true)
        RunLoop.main.add(animationTimer, forMode: .common)
        timer = animationTimer
    }

    @objc private func updateAnimation() {
        let now = ProcessInfo.processInfo.systemUptime
        let pose = playback.pose(at: now)
        let focus = playback.focus(at: now)
        let isPetting = petting || now < demoPetUntil
        if pointer.buttons != 0 {
            // Global monitors miss the up event when it goes to our own window.
            pointer.release(~UInt(bitPattern: NSEvent.pressedMouseButtons), at: now)
        }
        if let start = demoMouseAt, now - start >= DeskPointer.demoDuration { demoMouseAt = nil }
        let demo = demoMouseAt.map { DeskPointer.demo(at: now - $0) }
        // Pass both inputs through. The pose solver assigns the free paw or
        // yields both paws to a chord without cancelling a held button.
        let isMouseMoving = !isPetting && paperQueuedUntil == nil
            && (demo != nil || pointer.active(at: now))
        let touching = isMouseMoving && motion.mouseAmount >= 0.87 && motion.leftLift < 0.075
        let sample = pointer.sample(at: now, touching: touching)
        let wheelImpulse = isMouseMoving ? (demo?.wheel ?? sample.wheel) : 0
        if let queuedUntil = paperQueuedUntil, motion.amount < 0.085 || now >= queuedUntil {
            _ = paper?.start(at: now)
            paperQueuedUntil = nil
        }
        let paperFrame = paper?.frame(at: now)
        let paperOpacity = paper?.paperOpacity(at: now) ?? 1
        if paperFrame == nil {
            let offset = demo?.offset ?? pointer.offset
            let gaze = demo == nil ? pointerGaze : CGPoint(x: offset.x / 22, y: offset.y / 14)
            let blink = max(0, 1 - abs(now - blinkAt - 0.080) / 0.080)
            motion.advance(pose: pose, by: min(0.1, max(0, now - lastTick)), focus: focus,
                           mouse: isMouseMoving, petting: isPetting,
                           mousePress: isMouseMoving && (demo?.press ?? sample.press),
                           mouseOffset: offset, pointerGaze: gaze, blink: blink, resting: resting,
                           wheel: wheelImpulse)
        } else if !motion.isStill {
            motion = TypingBodyMotion()
        }
        lastTick = now
        let asleep = resting && now - blinkAt > 0.62
        if pose.isIdle && (asleep || motion.isStill) && focus == nil && !isMouseMoving && !isPetting
            && paperQueuedUntil == nil && paper?.needsUpdate(at: now) != true {
            if !asleep { motion = TypingBodyMotion() }
            timer?.invalidate()
            timer = nil
            scheduleRest()
        }

        let status: String
        if paperFrame != nil {
            status = "玩纸团"
        } else if resting {
            status = "打盹"
        } else if isPetting {
            status = "摸头摇尾巴"
        } else if pose.aPressure > 0 && pose.pPressure > 0 {
            status = "双爪按键"
        } else if motion.mouseAmount > 0.90 && motion.rightDown > 0 {
            status = "键鼠同时操作"
        } else if !pose.isIdle {
            status = "陪打字"
        } else if isMouseMoving {
            status = "陪用鼠标"
        } else {
            status = "待机"
        }
        canvas.update(pose: pose, motion: motion, paperFrame: paperFrame,
                      paperOpacity: paperOpacity, status: status)
    }

    private func restorePosition() {
        guard let main = NSScreen.main ?? NSScreen.screens.first else { return }
        defer {
            if let lastInputStatus { keyboardNotice.update(status: lastInputStatus, anchor: panel.frame) }
        }
        if let point = homePosition {
            let frame = NSRect(origin: point, size: size)
            if let screen = NSScreen.screens.max(by: {
                intersectionArea(frame, $0.visibleFrame) < intersectionArea(frame, $1.visibleFrame)
            }), intersectionArea(frame, screen.visibleFrame) > 0 {
                let safe = screen.visibleFrame
                panel.setFrameOrigin(NSPoint(x: max(safe.minX, min(point.x, safe.maxX - size.width)),
                                             y: max(safe.minY, min(point.y, safe.maxY - size.height))))
                return
            }
        }
        let safe = main.visibleFrame
        panel.setFrameOrigin(NSPoint(x: safe.maxX - size.width - 14, y: safe.minY + 12))
    }

    private func intersectionArea(_ first: NSRect, _ second: NSRect) -> CGFloat {
        let overlap = first.intersection(second)
        return overlap.isNull ? 0 : overlap.width * overlap.height
    }

    private func finishMoving() {
        homePosition = panel.frame.origin
        restorePosition()
        homePosition = panel.frame.origin
        UserDefaults.standard.set(NSStringFromPoint(panel.frame.origin), forKey: positionKey)
    }

    @objc private func resetPosition() {
        homePosition = nil
        UserDefaults.standard.removeObject(forKey: positionKey)
        restorePosition()
    }

    @objc private func changeSize(_ sender: NSMenuItem) {
        guard let option = PetSize(rawValue: sender.tag), option != petSize else { return }
        let frame = panel.frame
        petSize = option
        UserDefaults.standard.set(option.rawValue, forKey: sizeKey)
        panel.setFrame(NSRect(x: frame.maxX - size.width, y: frame.minY,
                              width: size.width, height: size.height), display: true)
        finishMoving()
    }

    @objc private func togglePassThrough() {
        panel.ignoresMouseEvents.toggle()
        UserDefaults.standard.set(panel.ignoresMouseEvents, forKey: passThroughKey)
    }

    @objc private func quit() { NSApp.terminate(nil) }
}
