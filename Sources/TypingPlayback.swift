import CoreGraphics

struct TypingPlayback {
    static let hoverReach = 0.94

    struct KeyLight: Equatable {
        let key: TypingKey
        let intensity: Double
    }

    struct Pose: Equatable {
        static let idle = Pose(a: 0, p: 0, aPressure: 0, pPressure: 0, isIdle: true)

        let a: Double
        let p: Double
        let aPressure: Double
        let pPressure: Double
        let isIdle: Bool
        var aTarget: CGPoint? = nil
        var pTarget: CGPoint? = nil
        var aKey: TypingKey? = nil
        var pKey: TypingKey? = nil
        var lights: [KeyLight] = []
        // The common ready position is the origin of each independent reach.
        var ready = 0.0
        var aLift = 0.0
        var pLift = 0.0
        var chordHeld = false
    }

    private var right = Paw()
    private var left = Paw()
    private var latestKey: TypingKey?
    private var downOrder: [TypingKey] = []
    // Only live key caps and the short release fade, independent of the paw's travel.
    private var lightUntil: [TypingKey: Double] = [:]
    private var focusUntil = 0.0
    private var readyStart = -Double.infinity
    private var readyStartValue = 0.0
    private var readyUntil = -Double.infinity
    private var preview: [KeyChange] = []
    private var previewKeys: Set<TypingKey> = []

    mutating func press(_ key: TypingKey, at now: Double, holdUntil: Double = 0) {
        cancelPreview(at: now)
        apply(key, isDown: true, at: now, holdUntil: holdUntil)
    }

    mutating func release(_ key: TypingKey, at now: Double) {
        apply(key, isDown: false, at: now)
    }

    func focus(at now: Double) -> CGPoint? {
        (right.isHeld || left.isHeld || now < focusUntil) ? latestKey?.center : nil
    }

    var isHoldingKey: Bool { !downOrder.isEmpty }

    @discardableResult
    mutating func preview(_ keys: [TypingKey], at now: Double) -> Bool {
        guard !keys.isEmpty, !(right.isHeld || left.isHeld) else { return false }
        preview = keys.enumerated().flatMap { index, key in
            let lag = 0.18 * Double(index)
            return [KeyChange(key: key, isDown: true, at: now + lag),
                    KeyChange(key: key, isDown: false, at: now + lag + 0.72)]
        }.sorted { $0.at < $1.at }
        return true
    }

    mutating func pose(at now: Double) -> Pose {
        while let next = preview.first, next.at <= now {
            preview.removeFirst()
            if next.isDown { previewKeys.insert(next.key) } else { previewKeys.remove(next.key) }
            apply(next.key, isDown: next.isDown, at: next.at)
        }
        let a = right.position(at: now)
        let p = left.position(at: now)
        let ready = readyAmount(at: now)
        lightUntil = lightUntil.filter { $0.value > now }
        let lights = lightUntil.map { KeyLight(key: $0.key, intensity: min(1, ($0.value - now) / 0.09)) }
        if a.reach == 0 && p.reach == 0 && ready == 0 && preview.isEmpty && lights.isEmpty { return .idle }
        return Pose(a: a.reach, p: p.reach, aPressure: a.pressure, pPressure: p.pressure, isIdle: false,
                    aTarget: a.target, pTarget: p.target, aKey: a.key, pKey: p.key, lights: lights,
                    ready: ready, aLift: a.lift, pLift: p.lift, chordHeld: left.isHeld && right.isHeld)
    }

    private static func smooth(_ value: Double) -> Double {
        let t = min(1, max(0, value))
        return t * t * (3 - 2 * t)
    }

    private func readyAmount(at now: Double) -> Double {
        guard now >= readyStart else { return 0 }
        if downOrder.isEmpty && now >= readyUntil {
            return 1 - Self.smooth((now - readyUntil) / 0.30)
        }
        return readyStartValue + (1 - readyStartValue) * Self.smooth((now - readyStart) / 0.14)
    }

    private mutating func apply(_ key: TypingKey, isDown: Bool, at now: Double, holdUntil: Double = 0) {
        if isDown {
            guard !downOrder.contains(key) else { return }
            if downOrder.isEmpty && now >= readyUntil {
                readyStartValue = readyAmount(at: now)
                readyStart = now
            }
            readyUntil = now + 1.20
            downOrder.append(key)
            lightUntil[key] = .infinity
            latestKey = key
            focusUntil = now + 0.32
            if key.side == .right { right.press(key, at: now, holdUntil: holdUntil) }
            else { left.press(key, at: now, holdUntil: holdUntil) }
        } else {
            guard let index = downOrder.firstIndex(of: key) else { return }
            downOrder.remove(at: index)
            readyUntil = max(readyUntil, now + 0.35)
            latestKey = downOrder.last ?? key
            let litThrough = key.side == .right ? right.release(key, at: now) : left.release(key, at: now)
            lightUntil[key] = litThrough + 0.14
            focusUntil = now + 0.32
        }
    }

    mutating func cancelPreview(at now: Double) {
        preview.removeAll(keepingCapacity: true)
        for key in previewKeys { apply(key, isDown: false, at: now) }
        previewKeys.removeAll(keepingCapacity: true)
    }

    private struct KeyChange {
        let key: TypingKey
        let isDown: Bool
        let at: Double
    }

    private struct Position {
        static let rest = Position(reach: 0, pressure: 0, target: nil, key: nil)
        let reach: Double
        let pressure: Double
        let target: CGPoint?
        let key: TypingKey?

        var lift = 0.0
    }

    private struct Transition {
        let from: Position
        let to: Position
        let start: Double
        let duration: Double
        var arc = 0.0

        func position(at now: Double) -> Position {
            let t = max(0, (now - start) / duration)
            guard t < 1 else { return to }
            let travel = TypingPlayback.smooth(t)
            let reach = from.reach + (to.reach - from.reach) * travel
            // Weight the key coordinates by their contribution to the actual
            // wrist. A new target during a return should never cause a detour.
            let center: CGPoint?
            if let origin = from.target, let destination = to.target, reach > 0 {
                let fraction = travel * to.reach / reach
                center = CGPoint(x: origin.x + (destination.x - origin.x) * fraction,
                                 y: origin.y + (destination.y - origin.y) * fraction)
            } else {
                center = from.target ?? to.target
            }
            var pressure = from.pressure * (1 - travel)
            var lift = from.lift * (1 - travel)
            if to.pressure > 0 {
                // Release a previous cap *while* travelling to the new one.
                // The toe rises before mid-flight and settles last.
                // At very high cadence one frame is all we have to show a lift.
                let edge = max(0.04, min(1.0, (duration - 1.0 / 60) / 0.022))
                let retract = 1 - TypingPlayback.smooth(t / (0.30 * edge))
                let land = TypingPlayback.smooth(1 - (1 - t) / (0.38 * edge))
                pressure = from.pressure * retract + land
                let arch = sin(.pi * sqrt(travel))
                lift = min(1, lift + (1 - from.lift) * arc * arch)
            }
            return Position(reach: reach, pressure: pressure, target: center, key: to.key ?? from.key, lift: lift)
        }
    }

    private struct Paw {
        private var held: [TypingKey] = []
        private var path: [Transition] = []
        private var contact: Position = .rest
        private var visibleUntil = 0.0
        private var landAt = -Double.infinity
        private var lastStrike = -Double.infinity
        private var hoverUntil = 0.0
        private var resumeAt: Double?

        var isHeld: Bool { !held.isEmpty }

        private func sample(at now: Double) -> Position {
            path.last(where: { $0.start <= now })?.position(at: now) ?? path.first?.from ?? .rest
        }

        mutating func position(at now: Double) -> Position {
            if let due = resumeAt, due <= now, let previous = held.last {
                resumeAt = nil
                reach(for: previous, at: due)
            }
            return sample(at: now)
        }

        mutating func press(_ key: TypingKey, at now: Double, holdUntil: Double) {
            guard !held.contains(key) else { return }
            _ = position(at: now)
            resumeAt = nil
            held.append(key)
            reach(for: key, at: now)
            visibleUntil = max(visibleUntil, holdUntil)
        }

        mutating func release(_ key: TypingKey, at now: Double) -> Double {
            guard let index = held.firstIndex(of: key) else { return now }
            _ = position(at: now)
            let wasCurrent = index == held.count - 1
            held.remove(at: index)
            guard wasCurrent else { return now }
            if resumeAt != nil {
                // A previous key can be released before the paw returns to it.
                if held.isEmpty { resumeAt = nil }
                return now
            }

            let releaseAt = max(now, visibleUntil)
            let rebound = Position(reach: TypingPlayback.hoverReach, pressure: 0,
                                   target: contact.target, key: key)
            let from = sample(at: releaseAt)
            path.removeAll { $0.start >= releaseAt }
            path.append(Transition(from: from, to: rebound, start: releaseAt, duration: 0.078))
            path.append(Transition(from: rebound, to: .rest, start: max(hoverUntil, releaseAt + 0.078),
                                   duration: 0.205))
            if !held.isEmpty { resumeAt = max(now + 0.10, releaseAt + 0.025) }
            return releaseAt
        }

        private mutating func reach(for key: TypingKey, at now: Double) {
            let cadence = now - lastStrike
            lastStrike = now
            var previous = sample(at: now)
            let approach = path.last { $0.to.pressure == 1 }
            path.removeAll(keepingCapacity: true)
            // When a second stroke interrupts the approach, finish the
            // current contact before lifting. Retain at most one landing,
            // even if the event loop delivered a whole burst at once.
            let frame = 1.0 / 60
            var start = now
            if now < landAt + frame {
                let end = min(landAt, now + frame)
                if end > now, landAt <= end + 0.00001, let approach {
                    path.append(approach)
                } else if end > now {
                    path.append(Transition(from: previous, to: contact, start: now, duration: end - now))
                }
                previous = contact
                start = end + frame
            }
            let home = CGPoint(x: key.side == .right ? 510 : 382, y: 583)
            let origin = previous.target ?? home
            let dx = key.center.x - (home.x + (origin.x - home.x) * previous.reach)
            let dy = key.center.y - (home.y + (origin.y - home.y) * previous.reach)
            let distance = hypot(dx, dy)
            let duration = min(0.085, 0.050 + distance * 0.00016, max(frame, cadence - frame))
            let amplitude = min(1, 0.36 + distance / 225)
            contact = Position(reach: 1, pressure: 1, target: key.center, key: key)
            path.append(Transition(from: previous, to: contact, start: start, duration: duration, arc: amplitude))
            landAt = start + duration
            visibleUntil = landAt + 0.060
            hoverUntil = now + 0.45
        }
    }
}
