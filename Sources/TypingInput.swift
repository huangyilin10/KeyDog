import Carbon.HIToolbox
import CoreGraphics
import Foundation

enum TypingInputStatus: Equatable {
    case permissionRequired
    case listenerUnavailable
    case secureInput
    case listening
}

@MainActor
final class TypingInput {
    private let onKeyChange: (TypingKey, Bool) -> Void
    private var tap: CFMachPort?
    private var source: CFRunLoopSource?
    private var heldKeys: [TypingKey: TimeInterval] = [:]
    private var watchdog: Timer?
    private var onStatusChange: ((TypingInputStatus) -> Void)?
    private var lastStatus: TypingInputStatus?

    var bothPawsActive: Bool {
        heldKeys.keys.contains(where: { $0.side == .left })
            && heldKeys.keys.contains(where: { $0.side == .right })
    }

    init(onKeyChange: @escaping (TypingKey, Bool) -> Void) {
        self.onKeyChange = onKeyChange
    }

    @discardableResult
    func start(onStatusChange: ((TypingInputStatus) -> Void)? = nil) -> Bool {
        self.onStatusChange = onStatusChange
        lastStatus = nil
        return refresh() == .listening
    }

    private func checkPeriodically(secure: Bool) {
        watchdog?.invalidate()
        let timer = Timer(timeInterval: secure ? 0.15 : 1, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated { _ = self?.refresh() }
        }
        timer.tolerance = secure ? 0.02 : 0.15
        RunLoop.main.add(timer, forMode: .common)
        watchdog = timer
    }

    @discardableResult
    func refresh() -> TypingInputStatus {
        let status = refreshTap()
        if lastStatus != status {
            lastStatus = status
            checkPeriodically(secure: status == .secureInput)
            onStatusChange?(status)
        }
        return status
    }

    private func refreshTap() -> TypingInputStatus {
        guard CGPreflightListenEventAccess() else {
            removeTap()
            return .permissionRequired
        }
        guard !IsSecureEventInputEnabled() else {
            removeTap()
            return .secureInput
        }
        if let tap, CFMachPortIsValid(tap) {
            if CGEvent.tapIsEnabled(tap: tap) {
                releaseLostKeyUps()
                return .listening
            }
            releaseHeldKeys()
            if enable(tap) { return .listening }
        }
        return installTap()
    }

    func requestAccess() -> Bool {
        requestAccessStatus() == .listening
    }

    func requestAccessStatus() -> TypingInputStatus {
        if !CGPreflightListenEventAccess() {
            _ = CGRequestListenEventAccess()
        }
        return refresh()
    }

    @discardableResult
    func reconnect() -> TypingInputStatus {
        removeTap()
        return refresh()
    }

    private func installTap() -> TypingInputStatus {
        removeTap()

        let keyMask = (CGEventMask(1) << CGEventType.keyDown.rawValue)
            | (CGEventMask(1) << CGEventType.keyUp.rawValue)
        guard let tap = CGEvent.tapCreate(
            tap: .cgSessionEventTap,
            place: .tailAppendEventTap,
            options: .listenOnly,
            eventsOfInterest: keyMask,
            callback: Self.receive,
            userInfo: Unmanaged.passUnretained(self).toOpaque()
        ) else { return .listenerUnavailable }
        guard let source = CFMachPortCreateRunLoopSource(kCFAllocatorDefault, tap, 0) else {
            CFMachPortInvalidate(tap)
            return .listenerUnavailable
        }
        self.tap = tap
        self.source = source
        CFRunLoopAddSource(CFRunLoopGetMain(), source, .commonModes)
        if CGEvent.tapIsEnabled(tap: tap) || enable(tap) {
            return .listening
        }
        removeTap()
        return .listenerUnavailable
    }

    func stop() {
        watchdog?.invalidate()
        watchdog = nil
        onStatusChange = nil
        lastStatus = nil
        removeTap()
    }

    private func removeTap() {
        if let source {
            CFRunLoopRemoveSource(CFRunLoopGetMain(), source, .commonModes)
        }
        if let tap {
            CFMachPortInvalidate(tap)
        }
        source = nil
        tap = nil
        releaseHeldKeys()
    }

    private func enable(_ tap: CFMachPort) -> Bool {
        CGEvent.tapEnable(tap: tap, enable: true)
        return CGEvent.tapIsEnabled(tap: tap)
    }

    // The event source is installed on the main run loop. Listen without
    // changing the event so the foreground app still handles normal typing.
    private nonisolated static let receive: CGEventTapCallBack = { _, type, event, userInfo in
        guard let userInfo else { return Unmanaged.passUnretained(event) }
        let input = Unmanaged<TypingInput>.fromOpaque(userInfo).takeUnretainedValue()
        switch type {
        case .tapDisabledByTimeout, .tapDisabledByUserInput:
            MainActor.assumeIsolated { _ = input.refresh() }
        case .keyDown, .keyUp:
            guard let code = UInt16(exactly: event.getIntegerValueField(.keyboardEventKeycode)),
                  let key = TypingKey.at(code: code), !IsSecureEventInputEnabled() else { break }
            let isDown = type == .keyDown
            if isDown && (event.getIntegerValueField(.keyboardEventAutorepeat) != 0
                || !event.flags.intersection([.maskCommand, .maskControl, .maskAlternate]).isEmpty) { break }
            MainActor.assumeIsolated { input.setHeld(key, isDown: isDown) }
        default:
            break
        }
        return Unmanaged.passUnretained(event)
    }

    private func setHeld(_ key: TypingKey, isDown: Bool) {
        if isDown {
            // The tap already filters auto-repeat. A second physical press
            // means we missed the release, e.g. across a secure input field.
            if heldKeys.updateValue(ProcessInfo.processInfo.systemUptime, forKey: key) != nil {
                onKeyChange(key, false)
            }
            onKeyChange(key, true)
        } else if heldKeys.removeValue(forKey: key) != nil {
            onKeyChange(key, false)
        }
    }

    private func releaseHeldKeys() {
        let keys = heldKeys.keys
        heldKeys.removeAll()
        for key in keys { onKeyChange(key, false) }
    }

    private func releaseLostKeyUps() {
        let now = ProcessInfo.processInfo.systemUptime
        // Only reconcile releases for keys the authorized tap already delivered.
        // A release can be lost when a different app starts a protected input field.
        let released = heldKeys.keys.filter { key in
            guard let downAt = heldKeys[key], now - downAt >= 0.25 else { return false }
            return !CGEventSource.keyState(.combinedSessionState, key: CGKeyCode(key.code))
        }
        for key in released { setHeld(key, isDown: false) }
    }
}
