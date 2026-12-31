import AppKit

@MainActor
final class KeyboardNotice: NSObject {
    private final class NoticePanel: NSPanel {
        override var canBecomeKey: Bool { false }
        override var canBecomeMain: Bool { false }
    }

    private let openSettings: () -> Void
    private let retry: () -> Void
    private let tryout: () -> Void
    private let message = NSTextField(wrappingLabelWithString: "")
    private let action = NSButton()
    private lazy var panel = makePanel()
    private var shown: TypingInputStatus?
    private var postponed: TypingInputStatus?

    init(openSettings: @escaping () -> Void, retry: @escaping () -> Void, tryout: @escaping () -> Void) {
        self.openSettings = openSettings
        self.retry = retry
        self.tryout = tryout
        super.init()
    }

    func update(status: TypingInputStatus, anchor: NSRect) {
        switch status {
        case .listening, .secureInput:
            // A password field can temporarily pause an otherwise healthy tap.
            // Only a working connection starts a fresh notification cycle.
            if status == .listening { postponed = nil }
            hide()
            return
        case .permissionRequired, .listenerUnavailable:
            guard postponed != status else {
                hide()
                return
            }
        }
        if shown != status {
            shown = status
            let needsPermission = status == .permissionRequired
            let reason = needsPermission ? "请为 KeyDog 开启「输入监视」。" : "KeyDog 已获授权，但键盘连接暂时中断。"
            message.stringValue = reason + "\n只根据键位移动爪子，不记录输入内容。"
            action.title = needsPermission ? "打开输入监视…" : "重新连接"
            if let content = panel.contentView { panel.setContentSize(content.fittingSize) }
        }
        position(near: anchor)
        if !panel.isVisible { panel.orderFrontRegardless() }
    }

    @objc func dismiss() {
        guard let shown else { return }
        postponed = shown
        hide()
    }

    private func hide() {
        guard shown != nil else { return }
        panel.orderOut(nil)
        shown = nil
    }

    @objc private func connect() {
        switch shown {
        case .permissionRequired:
            dismiss()
            openSettings()
        case .listenerUnavailable:
            retry()
        default:
            break
        }
    }

    @objc private func tryKeys() {
        dismiss()
        tryout()
    }

    private func makePanel() -> NSPanel {
        let panel = NoticePanel(contentRect: NSRect(x: 0, y: 0, width: 278, height: 128),
                                styleMask: [.borderless, .nonactivatingPanel],
                                backing: .buffered, defer: false)
        panel.title = "KeyDog 键盘连接"
        panel.isOpaque = false
        panel.backgroundColor = .clear
        panel.isReleasedWhenClosed = false
        panel.hidesOnDeactivate = false
        panel.level = .floating
        panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .ignoresCycle]

        let content = NSVisualEffectView(frame: panel.contentRect(forFrameRect: panel.frame))
        content.material = .popover
        content.state = .active
        content.wantsLayer = true
        content.layer?.cornerRadius = 16
        content.layer?.cornerCurve = .continuous
        content.layer?.masksToBounds = true
        panel.contentView = content
        panel.hasShadow = true

        let icon = NSImageView()
        icon.image = NSImage(systemSymbolName: "keyboard", accessibilityDescription: nil)
        icon.symbolConfiguration = .init(pointSize: 14, weight: .medium)
        icon.contentTintColor = .black
        icon.wantsLayer = true
        icon.layer?.cornerRadius = 6
        icon.layer?.backgroundColor = NSColor(srgbRed: 1, green: 0.79, blue: 0.24, alpha: 1).cgColor
        let title = NSTextField(labelWithString: "跨 App 打字还没连接")
        title.font = .systemFont(ofSize: 14, weight: .semibold)
        message.font = .systemFont(ofSize: 12)
        message.textColor = .secondaryLabelColor
        message.preferredMaxLayoutWidth = 246
        let later = NSButton(title: "稍后", target: self, action: #selector(dismiss))
        let sample = NSButton(title: "先试按", target: self, action: #selector(tryKeys))
        action.target = self
        action.action = #selector(connect)
        action.bezelStyle = .rounded
        action.bezelColor = .controlAccentColor

        for view in [icon, title, message, later, sample, action] as [NSView] {
            view.translatesAutoresizingMaskIntoConstraints = false
            content.addSubview(view)
        }
        NSLayoutConstraint.activate([
            content.widthAnchor.constraint(equalToConstant: 278),
            icon.leadingAnchor.constraint(equalTo: content.leadingAnchor, constant: 16),
            icon.topAnchor.constraint(equalTo: content.topAnchor, constant: 14),
            icon.widthAnchor.constraint(equalToConstant: 26),
            icon.heightAnchor.constraint(equalToConstant: 22),
            title.leadingAnchor.constraint(equalTo: icon.trailingAnchor, constant: 8),
            title.centerYAnchor.constraint(equalTo: icon.centerYAnchor),
            message.topAnchor.constraint(equalTo: icon.bottomAnchor, constant: 8),
            message.leadingAnchor.constraint(equalTo: icon.leadingAnchor),
            message.trailingAnchor.constraint(equalTo: content.trailingAnchor, constant: -16),
            action.topAnchor.constraint(equalTo: message.bottomAnchor, constant: 14),
            action.trailingAnchor.constraint(equalTo: message.trailingAnchor),
            action.bottomAnchor.constraint(equalTo: content.bottomAnchor, constant: -14),
            later.centerYAnchor.constraint(equalTo: action.centerYAnchor),
            later.leadingAnchor.constraint(equalTo: icon.leadingAnchor),
            sample.centerYAnchor.constraint(equalTo: action.centerYAnchor),
            sample.trailingAnchor.constraint(equalTo: action.leadingAnchor, constant: -8)
        ])
        return panel
    }

    private func position(near anchor: NSRect) {
        let center = NSPoint(x: anchor.midX, y: anchor.midY)
        guard let screen = NSScreen.screens.first(where: { $0.frame.contains(center) }) ?? NSScreen.main else { return }
        let bounds = screen.visibleFrame.insetBy(dx: 10, dy: 10)
        let size = panel.frame.size
        let x = min(max(bounds.minX, center.x - size.width / 2), bounds.maxX - size.width)
        let y = min(max(bounds.minY, center.y - size.height / 2), bounds.maxY - size.height)
        let candidates = [
            NSPoint(x: x, y: anchor.maxY + 10),
            NSPoint(x: x, y: anchor.minY - size.height - 10),
            NSPoint(x: anchor.minX - size.width - 10, y: y),
            NSPoint(x: anchor.maxX + 10, y: y)
        ]
        let origin = candidates.first { bounds.contains(NSRect(origin: $0, size: size)) }
            ?? NSPoint(x: bounds.minX, y: bounds.maxY - size.height)
        panel.setFrameOrigin(NSPoint(x: origin.x.rounded(), y: origin.y.rounded()))
    }
}
