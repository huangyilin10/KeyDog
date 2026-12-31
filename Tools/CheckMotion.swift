import CoreGraphics
import Foundation
import simd
import ImageIO

/// Drives the production animation on an offscreen canvas. No keyboard or mouse access.
@main
struct CheckMotion {
    static func main() {
        let bundle = Bundle(path: FileManager.default.currentDirectoryPath + "/KeyDog.app")!
        let keys = (0..<128).compactMap { TypingKey.at(code: UInt16($0)) }
        let a = TypingKey.a, p = TypingKey.p
        checkFirstTap(keys)
        checkRapidTyping()
        checkReachAndRelease()
        for key in keys {
            var player = TypingPlayback()
            var rig = TypingBodyMotion()
            player.press(key, at: 0)
            player.release(key, at: 0.01)
            let screenRight = key.side == .right
            var contact: CGFloat = 0, inner: CGFloat = 0
            for i in 1...145 {
                let t = Double(i) / 60
                let pose = player.pose(at: t)
                rig.advance(pose: pose, by: 1.0 / 60, focus: player.focus(at: t))
                checkSeatedTyping(rig)
                if i == 60 {
                    // The paws linger for another 200 ms. The chest should
                    // already be close to upright before they settle.
                    precondition(pose.ready > 0.99 && rig.shift.y < 14, "Crouched between strokes on \(key.label)")
                }
                if i <= 9 { precondition(pose.lights.first?.key == key) }
                let pad = screenRight ? rig.rightPad : rig.leftPad
                if i == 6 {
                    precondition((screenRight ? pose.aPressure : pose.pPressure) == 1)
                    contact = pad.y
                }
                if i == 17 { inner = pad.y }
            }
            precondition(contact - inner > 25, "No visible lift on \(key.label)")
            precondition(player.pose(at: 2.2).isIdle && rig.isStill)
        }
        var count = 0
        for one in keys where one.side == .left {
            for two in keys where two.side == .right {
                var play = TypingPlayback()
                var rig = TypingBodyMotion()
                play.press(one, at: 0)
                play.press(two, at: 0.015)
                for i in 1...14 {
                    let now = Double(i) / 60
                    let pose = play.pose(at: now)
                    rig.advance(pose: pose, by: 1.0 / 60, focus: play.focus(at: now))
                    checkSeatedTyping(rig)
                    precondition(rig.rightPad.x - rig.leftPad.x > 55)
                    if i > 5 { precondition(pose.pPressure == 1 && pose.aPressure == 1) }
                    for leg in [Foreleg(rig,left:true), Foreleg(rig,left:false)] {
                        precondition(abs(simd_distance(leg.elbow,leg.shoulder)-Foreleg.upper) < 0.0001)
                        precondition(abs(simd_distance(leg.elbow,leg.wrist)-Foreleg.lower) < 0.0001)
                    }
                    let origin = CGPoint.zero.applying(rig.face)
                    let ear = CGPoint(x: 0, y: 300).applying(rig.face)
                    precondition(abs(hypot(ear.x - origin.x, ear.y - origin.y) - 300) < 0.001)
                }
                play.release(two, at: 0.26)
                precondition(play.focus(at: 0.28) == one.center)
                play.release(one, at: 0.3)
                precondition(play.pose(at: 1.81).isIdle)
                count += 1
            }
        }
        var fast = TypingPlayback()
        for i in 0..<80 {
            let now = Double(i) * 0.035
            let key = [a, TypingKey.at(code: 1)!, p, p][i % 4]
            fast.press(key, at: now)
            fast.release(key, at: now + 0.012)
            precondition(fast.pose(at: now + 0.018).lights.contains { $0.key == key })
        }
        precondition(fast.pose(at: 4.5).isIdle)
        var play = TypingPlayback()
        play.press(a, at: 0)
        play.press(TypingKey.at(code: 1)!, at: 0.02)
        play.release(TypingKey.at(code: 1)!, at: 0.07)
        precondition(play.pose(at: 0.2).aKey == a && play.focus(at: 0.2) == a.center)
        // Check actual paw/device registration after a short glide, reversal,
        // a button press and settling. Positions are in the 840 x 752 canvas.
        var mouse = TypingBodyMotion()
        for x: CGFloat in [-19, 19, 0] {
            let y: CGFloat = x > 0 ? 13 : -13
            for _ in 0..<36 {
                mouse.advance(pose: .idle, by: 1.0 / 60, mouse: true,
                              mousePress: x == 0, mouseOffset: CGPoint(x: x, y: y))
            }
            precondition(abs(mouse.mouseOffset.x - x) < 0.5)
            precondition(abs(mouse.mouseOffset.y - y) < 0.5)
            precondition(abs(mouse.leftPad.x - (115 + x)) < 1)
            precondition(abs(mouse.leftPad.y - (638 + y + 5 * mouse.mousePressure)) < 1)
            precondition(abs(mouse.rightPad.y - 583) < 0.5)
            let grip = Foreleg(mouse,left:true)
            precondition(abs(simd_dot(grip.forward,grip.top)) < 0.001)
            let head = CGPoint(x: 453, y: 195).applying(mouse.face)
            precondition((355...385).contains(head.x) && (210...233).contains(head.y))
            precondition((-102 ... -90).contains(mouse.shift.x) && (27...37).contains(mouse.shift.y))
            precondition(abs(mouse.rightPad.x - 458) < 5)
            precondition(abs(simd_distance(grip.shoulder, grip.elbow) - Foreleg.upper) < 0.0001)
            precondition(abs(simd_distance(grip.elbow, grip.wrist) - Foreleg.lower) < 0.0001)
        }
        for _ in 0..<60 {
            mouse.advance(pose: .idle, by: 1.0 / 60)
        }
        precondition(mouse.isStill && mouse.mouseOffset.x.magnitude < 0.1 && mouse.mouseOffset.y.magnitude < 0.1)
        // Moving from the mouse to either edge must not spring upright
        // or send the other paw out while the torso is still on the left.
        for key in keys {
            var rig = TypingBodyMotion()
            var playback = TypingPlayback()
            for _ in 0..<28 { rig.advance(pose: .idle, by: 1.0 / 60, mouse: true) }
            let hold = rig.minimumKeyHold(interruptsPaper: false, dragging: false)
            playback.press(key, at: 0, holdUntil: hold)
            playback.release(key, at: 0.012)
            for i in 1...30 {
                let time = Double(i) / 60
                let pose = playback.pose(at: time)
                let previous = rig.shift.y
                rig.advance(pose: pose, by: 1.0 / 60, focus: playback.focus(at: time))
                checkSeatedTyping(rig)
                precondition(rig.shift.y >= 20 && abs(previous - rig.shift.y) < 3,
                             "Sudden rise on mouse handoff to \(key.label)")
                precondition(rig.rightPad.x - rig.leftPad.x >= 71)
                if rig.mouseLeanWeight > 0.77 { precondition(rig.rightPad.x < 532) }
                if i == 12 {
                    let pad = key.side == .left ? rig.leftPad : rig.rightPad
                    precondition(abs(pad.y - min(687, key.center.y - 11)) < 2)
                    precondition(abs(pad.x - min(762, max(208, key.center.x))) < 2)
                    precondition((key.side == .left ? rig.leftDown : rig.rightDown) > 0.99)
                }
            }
        }
        for key in keys {
            var rig = TypingBodyMotion()
            var input = TypingPlayback()
            for i in 1...96 {
                let t = Double(i)/60
                if i == 32 { input.press(key,at:t) }
                let pose = input.pose(at:t)
                let offset = CGPoint(x:i<46 ? -22 : 22, y:i<46 ? -14 : 14)
                rig.advance(pose:pose,by:1.0/60,focus:input.focus(at:t),mouse:true,mousePress:true,
                            mouseOffset:offset,pointerGaze:CGPoint(x:0.7,y:-0.5),wheel:i==65 ? 1 : 0)
                checkSeatedTyping(rig)
                if i>=31 {
                    precondition(abs(rig.leftPad.x - 115 - rig.mouseOffset.x) < 0.1)
                    precondition(rig.mousePressure > 0.98)
                }
                if i>42 {
                    precondition(abs(rig.rightPad.x - min(762, max(208, key.center.x))) < 1)
                    precondition(abs(rig.rightPad.y - min(687, key.center.y - 11)) < 1)
                }
                if i==66 { precondition(rig.scroll > 0.25) }
            }
        }
        var pointer = DeskPointer()
        // A tap in an input field must yield to typing. Real dragging stays active.
        pointer.press(1, at: 0.10)
        pointer.release(1, at: 0.17)
        precondition(pointer.active(at: 0.20))
        pointer.beginTyping(at: 0.20)
        precondition(!pointer.sample(at: 0.21, touching: true).press)
        pointer.move(by: CGPoint(x: 2, y: 1), at: 0.23)
        precondition(!pointer.active(at: 0.23))
        pointer.move(by: CGPoint(x: 8, y: 2), at: 0.24)
        precondition(pointer.active(at: 0.24))
        pointer = DeskPointer()
        pointer.press(1, at: 0)
        pointer.beginTyping(at: 0.05)
        precondition(pointer.buttons == 1 && pointer.active(at: 0.05))
        pointer.move(by: CGPoint(x: 40,y: -30), at: 0.1)
        precondition(pointer.offset == CGPoint(x: 22,y: -14))
        pointer.move(by: CGPoint(x: -80,y: 60), at: 0.2)
        precondition(pointer.offset == CGPoint(x: -22,y: 14))
        precondition(pointer.sample(at: 3,touching: true).press)
        pointer.release(1,at: 3.1)
        precondition(!pointer.sample(at: 3.2,touching: true).press && pointer.active(at: 4.4))
        precondition(!pointer.active(at: 4.6))
        var mixed = TypingPlayback()
        precondition(mixed.preview([.p],at: 0.94))
        var dog = TypingBodyMotion()
        for frame in 0..<159 {
            let t = Double(frame)/60
            let signal = DeskPointer.demo(at:t)
            let pose = mixed.pose(at:t)
            dog.advance(pose:pose,by:1.0/60,focus:mixed.focus(at:t),mouse:true,
                        mousePress:signal.press,mouseOffset:signal.offset,wheel:signal.wheel)
            if (68..<95).contains(frame) {
                precondition(dog.mousePressure > 0.95 && dog.rightDown > 0.95)
                precondition(abs(dog.leftPad.x-dog.mouseOffset.x-115) < 0.001)
            }
        }
        let artwork = TypingArtwork(bundle: bundle)!
        checkMouseSeat(artwork)
        var paper = PaperPlay(artwork: artwork, bundle: bundle)!
        precondition(paper.start(at: 0))
        checkReturn(artwork, paper)
        precondition(paper.headBounds(at: 3)?.contains(CGPoint(x: 270, y: 420)) == true)
        paper.interrupt(at: 3)
        paper.interrupt(at: 3.08)
        precondition(paper.frame(at: 3.13) == nil && paper.paperOpacity(at: 3.13) == 1)
        precondition(paper.start(at: 4))
        paper.interrupt(at: 10)
        precondition(paper.frame(at: 10.13) == nil && paper.paperOpacity(at: 10.13) == 0)
        precondition(paper.paperOpacity(at: 20) == 1)
        print("PASS \(keys.count) single keys, \(count) opposite-paw chords, 80 rapid taps, mouse contact, 55 mouse-to-key transitions, 55 keys while dragging, seated posture, fixed-length bones, gaze, rigid face and paper interruption")
        if CommandLine.arguments.count > 1 { render(bundle, to: URL(fileURLWithPath: CommandLine.arguments[1])) }
    }

    // In the 840 pt illustration, keep the ribs within 35 pt of seated
    // height (about 6.7 pt at default size), including a drag + distant key.
    private static func checkSeatedTyping(_ rig: TypingBodyMotion) {
        precondition(rig.shift.y * 0.86 < 35, "Chest dropped while typing")
        let head = CGPoint(x: 453, y: 195).applying(rig.face)
        precondition(head.y - 195 < 56, "Head dropped while typing")
    }

    private static func checkReachAndRelease() {
        // Compare a near key with the two outermost corners. A perfectly
        // rigid dog would pass an upper bound on drop alone.
        let near = TypingKey.at(code: 49)!
        let farLeft = TypingKey.at(code: 51)!, farRight = TypingKey.at(code: 50)!
        for rate in [30, 60, 120] {
            let dt = 1.0 / Double(rate)
            var nearDrop = 0.0
            for keys in [[near], [farLeft, farRight]] {
                var rig = TypingBodyMotion(), input = TypingPlayback()
                for key in keys { input.press(key, at: 0) }
                for i in 1...(rate * 3) {
                    let t = Double(i) * dt
                    if i == rate { for key in keys { input.release(key, at: t) } }
                    let pose = input.pose(at: t)
                    rig.advance(pose: pose, by: dt, focus: input.focus(at: t))
                    checkSeatedTyping(rig)
                    if i == rate - 1 {
                        if keys.count == 1 {
                            nearDrop = rig.shift.y
                            precondition(nearDrop > 10)
                        } else {
                            precondition(rig.shift.y > nearDrop + 5 && rig.gaze.x > 0.9)
                            for left in [true, false] {
                                let leg = Foreleg(rig, left: left)
                                precondition(simd_distance(leg.root, leg.shoulder) < 140)
                                precondition(simd_distance(leg.shoulder, leg.wrist) < Foreleg.upper + Foreleg.lower - 8)
                            }
                        }
                    }
                }
                precondition(rig.isStill)
            }
        }
        print("PASS near key, wide chord, shoulder travel and return at 30, 60 and 120 fps")
    }

    // Count a stroke only on an actual lit-key contact after a separate
    // lift. Matching the sequence per paw also detects a missed repeat.
    private static func checkRapidTyping() {
        let patterns: [[UInt16]] = [[0, 1], [0, 3], [0], [35, 37], [0, 35], [0, 1, 35, 35]]
        var total = 0
        for hz in [60, 120] {
            for interval in [0.035, 0.060, 0.080, 0.100] {
                for codes in patterns {
                    let keys = (0..<80).map { TypingKey.at(code: codes[$0 % codes.count])! }
                    for phase in [0.0, 0.27, 0.73] {
                        let dt = 1.0 / Double(hz)
                        var input = TypingPlayback(), rig = TypingBodyMotion()
                        var event = 0, down = [false, false], hits = [[TypingKey](), [TypingKey]()]
                        let end = Int((interval * Double(keys.count) + 0.3) / dt)
                        for frame in 1...end {
                            let now = Double(frame) * dt
                            while event < keys.count * 2 {
                                let index = event / 2, press = event.isMultiple(of: 2)
                                let time = phase * dt + Double(index) * interval + (press ? 0 : 0.012)
                                if time > now + 1e-9 { break }
                                if press {
                                    rig.strike()
                                    input.press(keys[index], at: time, holdUntil: time + rig.minimumKeyHold(interruptsPaper: false, dragging: false))
                                } else { input.release(keys[index], at: time) }
                                event += 1
                            }
                            let pose = input.pose(at: now)
                            rig.advance(pose: pose, by: dt, focus: input.focus(at: now))
                            checkSeatedTyping(rig)
                            for side in 0...1 {
                                let pressure = side == 0 ? rig.leftDown : rig.rightDown
                                if pressure < 0.5 { down[side] = false }
                                guard !down[side], pressure >= 0.85,
                                      let key = side == 0 ? pose.pKey : pose.aKey,
                                      pose.lights.contains(where: { $0.key == key }) else { continue }
                                let pad = side == 0 ? rig.leftPad : rig.rightPad
                                let error = hypot(pad.x - key.center.x, pad.y - (key.center.y - 11))
                                if error <= 12 {
                                    hits[side].append(key)
                                    down[side] = true
                                }
                            }
                        }
                        for side in 0...1 {
                            let expected = keys.filter { $0.side == (side == 0 ? .left : .right) }
                            precondition(hits[side] == expected,
                                "Missed or reordered contacts for \(codes) at \(hz) Hz, \(interval) s, phase \(phase), side \(side): \(hits[side].count)/\(expected.count)")
                            total += hits[side].count
                        }
                    }
                }
            }
        }
        print("Fast typing: \(total) separate contacts at 60 and 120 Hz")
    }

    // The first key after a click can arrive anywhere along the reaching arc.
    // Count a hit only when the assigned paw, pressure and lit cap coincide.
    private static func checkFirstTap(_ keys: [TypingKey]) {
        var checked = 0
        for rate in [30, 60, 120] {
            let dt = 1.0 / Double(rate)
            for delay in [0, 0.05, 0.12, 0.22, 0.35, 0.61] {
                for key in keys {
                    var rig = TypingBodyMotion(), pointer = DeskPointer(), play = TypingPlayback()
                    pointer.press(1, at: -0.01)
                    pointer.release(1, at: 0)
                    for frame in 0..<Int(delay * Double(rate)) {
                        rig.advance(pose: .idle, by: dt, mouse: pointer.active(at: Double(frame) * dt))
                    }
                    pointer.beginTyping(at: delay)
                    let hold = rig.minimumKeyHold(interruptsPaper: false, dragging: pointer.buttons != 0)
                    play.press(key, at: delay, holdUntil: delay + hold)
                    play.release(key, at: delay + 0.01)
                    var hit = false
                    for frame in 1...(rate / 5) {
                        let now = delay + Double(frame) * dt
                        if frame == 1 { pointer.move(by: CGPoint(x: 1, y: 2), at: now) }
                        let pose = play.pose(at: now)
                        rig.advance(pose: pose, by: dt, focus: play.focus(at: now), mouse: pointer.active(at: now))
                        checkSeatedTyping(rig)
                        let pad = key.side == .left ? rig.leftPad : rig.rightPad
                        let pressure = key.side == .left ? rig.leftDown : rig.rightDown
                        let distance = hypot(pad.x - min(762, max(208, key.center.x)), pad.y - min(687, key.center.y - 11))
                        if pressure > 0.95 && distance < 3 && pose.lights.contains(where: { $0.key == key }) {
                            hit = true
                            break
                        }
                    }
                    precondition(hit, "Missed first tap on \(key.label) after \(delay)s at \(rate) fps")
                    checked += 1
                }
            }
        }
        print("PASS \(checked) first taps after clicking at 30, 60 and 120 fps")
    }

    private static func checkMouseSeat(_ art: TypingArtwork) {
        let bounds = CGRect(origin: .zero, size: TypingArtwork.size)
        let c = CGContext(data: nil, width: Int(bounds.width), height: Int(bounds.height),
                          bitsPerComponent: 8, bytesPerRow: 0, space: CGColorSpace(name: CGColorSpace.sRGB)!,
                          bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
        c.translateBy(x: 0, y: bounds.height)
        c.scaleBy(x: 1, y: -1)
        // Follow the right knee at the widest visible part of the curl.
        // Its contact shadow should stay on the knee even as the tip wags.
        var wag = TypingBodyMotion()
        let seam = 610...630
        var limits = (min: 0.0, max: 0.0)
        c.saveGState()
        c.clip(to: CGRect(x: 580, y: 440, width: 90, height: 90))
        for i in 0...60 {
            if i > 0 { wag.advance(pose: .idle, by: 1.0 / 60, petting: true) }
            limits.min = min(limits.min, wag.tailAngle)
            limits.max = max(limits.max, wag.tailAngle)
            c.clear(bounds)
            art.draw(in: bounds, context: c, pose: .idle, motion: wag)
            let row = c.data!.assumingMemoryBound(to: UInt8.self).advanced(by: c.bytesPerRow * 480)
            func green(_ x: Int) -> Int { Int(row[4 * x + 1]) }
            let edge = seam.min { green($0) < green($1) }!
            precondition((617...622).contains(edge) && row[4 * edge + 3] > 240,
                         "The shadow moved off the knee at frame \(i)")
            precondition(min(green(602), green(646)) - green(edge) >= 20,
                         "Tail merged with the right knee at frame \(i)")
        }
        c.restoreGState()
        precondition(limits.min < -0.12 && limits.max > 0.12)
        print("PASS seated right knee and 60 frames of wagging")
        // Compare the ribs alone. A reaching foreleg legitimately increases
        // the total occupied area, but must not widen the dog's body.
        let sections = [350, 370, 390, 415, 430]
        func widths(_ rig: TypingBodyMotion) -> [Int] {
            let path = WorkingPose(context: c, motion: rig).ribCage
            return sections.map { y in
                (180...625).reduce(0) { $0 + (path.contains(CGPoint(x: $1, y: y)) ? 1 : 0) }
            }
        }
        let seated = widths(TypingBodyMotion())
        var reach = TypingBodyMotion()
        var largestDelta = 0
        for frame in 1...140 {
            reach.advance(pose: .idle, by: 1.0 / 60, mouse: frame <= 50)
            let current = widths(reach)
            for i in sections.indices {
                let delta = abs(current[i] - seated[i])
                largestDelta = max(largestDelta, delta)
                precondition(delta * 100 <= seated[i] * 8,
                             "Frame \(frame) rib width at y=\(sections[i]) changed from \(seated[i]) to \(current[i])")
            }
            if frame == 50 { print("Rib widths at \(sections): seated \(seated), mouse \(current)") }
        }
        // Each haunch needs both a strip of gold at its seated position and a
        // darker inner fold. Compare within each row to tolerate shading and AA.
        let rows = Array(stride(from: 470, through: 555, by: 5))
        func check(_ rig: TypingBodyMotion, _ state: String) {
            c.clear(bounds)
            art.draw(in: bounds, context: c, pose: .idle, motion: rig)
            let pixels = c.data!.assumingMemoryBound(to: UInt8.self)
            for (side, thigh, fold) in [("left", 296, 310...366), ("right", 588, 508...573)] {
                let visible = rows.filter { y in
                    let row = pixels.advanced(by: y * c.bytesPerRow)
                    let g = Int(row[4 * thigh + 1])
                    guard row[4 * thigh + 3] > 220, g - Int(row[4 * thigh + 2]) > 60 else { return false }
                    return fold.filter { x in
                        row[4 * x + 3] > 220 && g - Int(row[4 * x + 1]) >= 10
                    }.count >= 2
                }.count
                precondition(visible * 5 >= rows.count * 3,
                             "\(state) \(side) haunch visible on only \(visible)/\(rows.count) rows")
            }
            guard rig.mouseAmount > 0.99 else { return }
            // Preserve the selected 0.2.4 posture across the mouse travel.
            let leg = Foreleg(rig, left: true)
            precondition(abs(leg.root.x - 291) < 1 && abs(leg.root.y - 326.7) < 1,
                         "\(state) moved the shoulder attachment from the 0.2.4 pose")
            if rig.mouseOffset == .zero && rig.mousePressure == 0 {
                let delta = leg.knuckle - leg.shoulder
                precondition(abs(hypot(delta.x, delta.y) - 262.2) < 1,
                             "Mouse reach changed from the 0.2.4 baseline")
            }
        }
        check(TypingBodyMotion(), "idle")
        for x: CGFloat in [-22, 0, 22] {
            for y: CGFloat in [-14, 0, 14] {
                var rig = TypingBodyMotion()
                let offset = CGPoint(x: x, y: y)
                for pressed in [false, true] {
                    for _ in 0..<42 {
                        rig.advance(pose: .idle, by: 1.0 / 60, mouse: true, mousePress: pressed, mouseOffset: offset)
                        precondition(rig.shift.y <= 37, "Mouse reach dropped the chest at \(offset)")
                    }
                    // Check leg visibility after the forepaw has passed the knee.
                    check(rig, "mouse \(offset), pressed=\(pressed)")
                }
            }
        }
        print("Mouse reach + return: largest rib width change \(largestDelta) pt, both haunches visible in 18 mouse states")
    }

    private static func checkReturn(_ art: TypingArtwork, _ paper: PaperPlay) {
        let bounds = CGRect(origin: .zero, size: TypingArtwork.size)
        let c = CGContext(data: nil, width: Int(bounds.width), height: Int(bounds.height),
                          bitsPerComponent: 8, bytesPerRow: 0, space: CGColorSpace(name: CGColorSpace.sRGB)!,
                          bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
        c.translateBy(x: 0, y: bounds.height)
        c.scaleBy(x: 1, y: -1)
        c.interpolationQuality = .high
        func pixels(_ pose: TypingPlayback.Pose, _ rig: TypingBodyMotion, clip: CGImage? = nil,
                    paperOpacity: CGFloat = 1) -> [UInt8] {
            c.clear(bounds)
            if let clip { TypingArtwork.draw(clip, in: bounds, context: c) }
            else { art.draw(in: bounds, context: c, pose: pose, motion: rig, paperOpacity: paperOpacity) }
            return Array(UnsafeRawBufferPointer(start: c.data!, count: c.bytesPerRow * c.height))
        }
        // The cream tufts and orange shoulders contrast most in the blue channel.
        let chest = (316..<536).flatMap { y in (366..<534).map { y * c.bytesPerRow + 4 * $0 + 2 } }
        let dt = 1.0 / 60
        for mouse in [true, false] {
            var play = TypingPlayback(), rig = TypingBodyMotion()
            var previous: [UInt8] = [], peak = 0, crossing = -1, finalStep = -1
            if !mouse { play.press(.a, at: 0); play.press(.p, at: 0) }
            for i in 1...180 {
                let t = Double(i) * dt
                if !mouse && i == 30 { play.release(.a, at: t); play.release(.p, at: t) }
                let pose = play.pose(at: t)
                rig.advance(pose: pose, by: dt, focus: play.focus(at: t), mouse: mouse && i < 30)
                let amount = max(rig.bend, abs(rig.lean), rig.mouseAmount, pose.a, pose.p)
                guard i >= 30 && amount < 0.06 else { continue }
                let settled = pose.isIdle && rig.isStill
                let current = pixels(pose, settled ? TypingBodyMotion() : rig)
                if !previous.isEmpty {
                    let changed = chest.filter { abs(Int(current[$0]) - Int(previous[$0])) > 32 }.count
                    peak = max(peak, changed)
                    if amount < 0.018 && crossing < 0 { crossing = changed }
                    if settled { finalStep = changed }
                } else { precondition(amount >= 0.018) }
                previous = current
                if settled { break }
            }
            // Allow a two-pixel shift at the moving edges of the chest.
            print("\(mouse ? "Mouse" : "A+P") return at 60 fps: of \(chest.count) chest pixels, \(crossing) changed across 0.018, \(finalStep) on settling, peak \(peak)")
            precondition(crossing >= 0 && crossing * 100 < chest.count * 2)
            precondition(finalStep >= 0 && finalStep * 100 < chest.count && peak * 100 < chest.count * 3)
        }
        let end = (1...600).first { !paper.isActive(at: Double($0) * dt) }!
        for t in [0, Double(end - 1) * dt] {
            let live = pixels(.idle, TypingBodyMotion(), paperOpacity: t == 0 ? 1 : 0)
            let frame = pixels(.idle, TypingBodyMotion(), clip: paper.frame(at: t)!)
            precondition(live == frame, "Paper clip does not match idle at \(t)")
        }
        print("Paper entrance and exit: pixel-identical to idle")
    }

    private static func render(_ bundle: Bundle, to url: URL) {
        let art = TypingArtwork(bundle: bundle)!
        let context = CGContext(data: nil, width: 320, height: 287, bitsPerComponent: 8, bytesPerRow: 0,
                                space: CGColorSpace(name: CGColorSpace.sRGB)!,
                                bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
        let bounds = CGRect(x: 0, y: 0, width: 320, height: 287)
        context.translateBy(x: 0, y: bounds.height)
        context.scaleBy(x: 1, y: -1)
        context.interpolationQuality = .high
        let dest = CGImageDestinationCreateWithURL(url as CFURL, "com.compuserve.gif" as CFString, 360, nil)!
        let loop = [kCGImagePropertyGIFDictionary: [kCGImagePropertyGIFLoopCount: 0]]
        CGImageDestinationSetProperties(dest, loop as CFDictionary)
        var play = TypingPlayback()
        var rig = TypingBodyMotion()
        let strokes = [(30, 0, 30), (43, 35, 34), (96, 2, 5), (105, 40, 5), (115, 3, 6),
                       (125, 38, 7), (134, 38, 6), (145, 49, 5), (262, 0, 23), (322, 35, 9), (387, 0, 16), (394, 35, 23)]
        for frame in 0..<720 {
            let t = Double(frame) / 60
            for (start, code, length) in strokes {
                let key = TypingKey.at(code: UInt16(code))!
                if frame == start { play.press(key, at: t); rig.strike() }
                if frame == start + length { play.release(key, at: t) }
            }
            let pose = play.pose(at: t)
            let gaze = CGPoint(x: sin(t*3.4), y: cos(t*3.1))
            rig.advance(pose: pose, by: 1.0 / 60, focus: play.focus(at: t),
                        mouse: (176..<375).contains(frame) || (490..<573).contains(frame), petting: (646..<681).contains(frame),
                        mousePress: (220..<301).contains(frame),
                        mouseOffset: CGPoint(x: gaze.x * 22, y: gaze.y * 14), pointerGaze: gaze, wheel:(345..<353).contains(frame) ? 1 : 0)
            guard frame % 2 == 0 else { continue }
            context.setFillColor(red: 0.16, green: 0.17, blue: 0.20, alpha: 1)
            context.fill(bounds)
            art.draw(in: bounds, context: context, pose: pose, motion: rig)
            let delay = [kCGImagePropertyGIFDictionary: [kCGImagePropertyGIFDelayTime: frame % 6 == 0 ? 0.04 : 0.03]]
            CGImageDestinationAddImage(dest, context.makeImage()!, delay as CFDictionary)
        }
        precondition(CGImageDestinationFinalize(dest))
    }
}
