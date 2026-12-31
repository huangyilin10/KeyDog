import AppKit
import Carbon.HIToolbox

@MainActor
final class KeyboardTryout {
    private let onChange: (TypingKey, Bool) -> Void
    private var panel: TryoutPanel?

    init(onChange: @escaping (TypingKey, Bool) -> Void) {
        self.onChange = onChange
    }

    func show(near anchor: NSRect) {
        let window = panel ?? TryoutPanel(onChange: onChange)
        panel = window
        window.position(near: anchor)
        if #available(macOS 14.0, *) {
            NSApp.activate()
        } else {
            NSApp.activate(ignoringOtherApps: true)
        }
        window.makeKeyAndOrderFront(nil)
        // Leave first responder on the panel itself, never on a text input.
        window.makeFirstResponder(nil)
    }

    func close() {
        panel?.close()
        panel = nil
    }

    private final class TryoutPanel: NSPanel {
        private let onChange: (TypingKey, Bool) -> Void
        private var held = Set<TypingKey>()
        private let left = NSImageView()
        private let right = NSImageView()
        private let prompt = NSTextField(labelWithString: "点这里继续试按")

        override var canBecomeKey: Bool { true }

        init(onChange: @escaping (TypingKey, Bool) -> Void) {
            self.onChange = onChange
            super.init(contentRect: NSRect(x: 0, y: 0, width: 268, height: 104),
                       styleMask: [.titled, .closable], backing: .buffered, defer: false)
            title = "KeyDog 试按键盘"
            isReleasedWhenClosed = false
            hidesOnDeactivate = false
            becomesKeyOnlyIfNeeded = false
            level = .floating
            collectionBehavior = [.moveToActiveSpace, .fullScreenAuxiliary]

            guard let contentView else { return }
            prompt.font = .systemFont(ofSize: 14, weight: .semibold)
            let row = NSStackView(views: [left, prompt, right])
            row.alignment = .centerY
            row.spacing = 10
            let help = NSTextField(wrappingLabelWithString: "仅在此窗口生效，切走即暂停。\n不记录输入内容。按 Esc 关闭。")
            help.preferredMaxLayoutWidth = 244
            help.font = .systemFont(ofSize: 12)
            help.textColor = .secondaryLabelColor
            help.alignment = .center
            let stack = NSStackView(views: [row, help])
            stack.orientation = .vertical
            stack.alignment = .centerX
            stack.spacing = 10
            stack.translatesAutoresizingMaskIntoConstraints = false
            contentView.addSubview(stack)
            NSLayoutConstraint.activate([
                stack.centerXAnchor.constraint(equalTo: contentView.centerXAnchor),
                stack.centerYAnchor.constraint(equalTo: contentView.centerYAnchor)
            ])
            updatePaws()
        }

        override func becomeKey() {
            super.becomeKey()
            prompt.stringValue = IsSecureEventInputEnabled() ? "安全输入期间暂停" : "试试同时按住 A 和 P"
        }

        override func resignKey() {
            releaseAll()
            prompt.stringValue = "点这里继续试按"
            super.resignKey()
        }

        override func close() {
            releaseAll()
            super.close()
        }

        override func keyDown(with event: NSEvent) {
            guard isKeyWindow, NSApp.isActive else { return }
            if event.keyCode == kVK_Escape {
                close()
                return
            }
            guard !IsSecureEventInputEnabled() else {
                releaseAll()
                prompt.stringValue = "安全输入期间暂停"
                return
            }
            guard !event.isARepeat, event.modifierFlags.intersection([.command, .control, .option]).isEmpty,
                  let key = TypingKey.at(code: event.keyCode), held.insert(key).inserted else { return }
            let both = held.contains { $0.side == .left } && held.contains { $0.side == .right }
            prompt.stringValue = both ? "双爪一起按下了" : "已收到本窗口按键"
            updatePaws()
            onChange(key, true)
        }

        override func keyUp(with event: NSEvent) {
            // Balance a previous down even when a modifier has since changed.
            guard let key = TypingKey.at(code: event.keyCode), held.remove(key) != nil else { return }
            updatePaws()
            onChange(key, false)
        }

        private func releaseAll() {
            guard !held.isEmpty else { return }
            let keys = held
            held.removeAll()
            updatePaws()
            for key in keys { onChange(key, false) }
        }

        private func updatePaws() {
            func update(_ view: NSImageView, side: TypingKey.Side, label: String) {
                let down = held.contains { $0.side == side }
                view.image = NSImage(systemSymbolName: down ? "pawprint.fill" : "pawprint",
                                     accessibilityDescription: label + (down ? "按下" : "松开"))
                view.contentTintColor = down ? .systemOrange : .tertiaryLabelColor
            }
            update(left, side: .left, label: "左爪")
            update(right, side: .right, label: "右爪")
        }

        func position(near anchor: NSRect) {
            let center = NSPoint(x: anchor.midX, y: anchor.midY)
            guard let screen = NSScreen.screens.first(where: { $0.frame.contains(center) }) ?? NSScreen.main else { return }
            let bounds = screen.visibleFrame.insetBy(dx: 12, dy: 12)
            let size = frame.size
            let x = min(max(bounds.minX, center.x - size.width / 2), bounds.maxX - size.width)
            let y = min(max(bounds.minY, center.y - size.height / 2), bounds.maxY - size.height)
            let candidates = [
                NSPoint(x: anchor.minX - size.width - 12, y: y),
                NSPoint(x: anchor.maxX + 12, y: y),
                NSPoint(x: x, y: anchor.maxY + 12),
                NSPoint(x: x, y: anchor.minY - size.height - 12)
            ]
            let origin = candidates.first { bounds.contains(NSRect(origin: $0, size: size)) }
                ?? NSPoint(x: bounds.minX, y: bounds.maxY - size.height)
            setFrameOrigin(NSPoint(x: origin.x.rounded(), y: origin.y.rounded()))
        }
    }
}
