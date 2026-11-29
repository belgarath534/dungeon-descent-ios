import Foundation
import Combine
import GameController
#if canImport(CoreHaptics)
import CoreHaptics
#endif

/// 12.4: game controllers (Xbox, PlayStation, Switch Pro, MFi and others).
/// Each button press is published; the dungeon turns it into a move (see
/// DungeonView.padPressed). The left stick works like the D-pad.
enum PadButton: String, Sendable {
    case a, b, x, y, lb, rb, lt, rt, up, down, left, right, menu, options
}

@MainActor
final class Gamepad: ObservableObject {
    static let shared = Gamepad()

    /// Every button press, once per press.
    let pressed = PassthroughSubject<PadButton, Never>()
    /// The connected controller's name, nil without one.
    @Published private(set) var name: String?

    private var current: GCController?
    private var stickDir: PadButton?
    private var started = false

    func start() {
        guard !started else { return }
        started = true
        let nc = NotificationCenter.default
        nc.addObserver(forName: .GCControllerDidConnect, object: nil, queue: .main) { [weak self] n in
            guard let c = n.object as? GCController else { return }
            MainActor.assumeIsolated { self?.attach(c, announce: true) }
        }
        nc.addObserver(forName: .GCControllerDidDisconnect, object: nil, queue: .main) { [weak self] n in
            guard let c = n.object as? GCController else { return }
            MainActor.assumeIsolated { self?.detach(c) }
        }
        if let c = GCController.controllers().first(where: { $0.extendedGamepad != nil }) { attach(c, announce: false) }
    }

    private func attach(_ c: GCController, announce: Bool) {
        guard let pad = c.extendedGamepad else { return }
        current = c
        let n = c.vendorName ?? "Game controller"
        name = n
        Haptics.shared.useController(c)
        func on(_ input: GCControllerButtonInput?, _ b: PadButton) {
            input?.pressedChangedHandler = { [weak self] _, _, down in
                guard down else { return }
                MainActor.assumeIsolated { self?.send(b) }
            }
        }
        on(pad.buttonA, .a); on(pad.buttonB, .b); on(pad.buttonX, .x); on(pad.buttonY, .y)
        on(pad.leftShoulder, .lb); on(pad.rightShoulder, .rb)
        on(pad.leftTrigger, .lt); on(pad.rightTrigger, .rt)
        on(pad.dpad.up, .up); on(pad.dpad.down, .down); on(pad.dpad.left, .left); on(pad.dpad.right, .right)
        on(pad.buttonMenu, .menu); on(pad.buttonOptions, .options)
        // The left stick: one press each time it's pushed past halfway.
        pad.leftThumbstick.valueChangedHandler = { [weak self] _, x, y in
            MainActor.assumeIsolated { self?.stick(x: x, y: y) }
        }
        if announce {
            Sound.sfx("sfx-unlock")
            Feedback.announce("\(n) connected. " + Self.guide)
        }
    }

    private func detach(_ c: GCController) {
        guard c == current else { return }
        current = nil
        name = nil
        Haptics.shared.useController(nil)
        Feedback.announce("Controller disconnected.")
        if let next = GCController.controllers().first(where: { $0.extendedGamepad != nil }) { attach(next, announce: true) }
    }

    private func stick(x: Float, y: Float) {
        let dir: PadButton? = max(abs(x), abs(y)) < 0.5 ? nil
            : abs(x) > abs(y) ? (x > 0 ? .right : .left) : (y > 0 ? .up : .down)
        if dir != stickDir, let dir { send(dir) }
        stickDir = dir
    }

    private func send(_ b: PadButton) { pressed.send(b) }

    /// What each button does (spoken on connect, and in Help).
    static let guide = "In the dungeon, move with the D-pad or the left stick, A searches the room, Y plays the audio map. "
        + "In a fight: A attacks, X heavy strike, B defends, Y drinks a potion, right trigger fires your gun, "
        + "the D-pad uses your first four skills, left bumper examines the enemy, left trigger flees. "
        + "Right bumper reads your status, the Options button opens your inventory, and the Menu button pauses."
}

// MARK: Custom haptics

/// 12.4: each moment has its own feel, on the phone and on the controller.
enum HapticKind {
    case tap, hit, crit, hurt(Double), success, warning, heartbeat, boss
}

@MainActor
final class Haptics {
    static let shared = Haptics()

    #if canImport(CoreHaptics) && !os(visionOS)
    private var phone: CHHapticEngine?
    private var pad: CHHapticEngine?
    private let phoneSupports = CHHapticEngine.capabilitiesForHardware().supportsHaptics
    #endif

    func useController(_ c: GCController?) {
        #if canImport(CoreHaptics) && !os(visionOS)
        pad?.stop()
        pad = c?.haptics?.createEngine(withLocality: .default)
        pad?.resetHandler = { [weak self] in Task { @MainActor in try? self?.pad?.start() } }
        try? pad?.start()
        #endif
    }

    /// True when it played on the phone (so the old generators aren't needed).
    @discardableResult
    func play(_ kind: HapticKind) -> Bool {
        #if canImport(CoreHaptics) && !os(visionOS)
        guard let pattern = try? CHHapticPattern(events: Self.events(kind), parameters: []) else { return false }
        if let pad { try? pad.makePlayer(with: pattern).start(atTime: CHHapticTimeImmediate) }
        guard phoneSupports else { return false }
        if phone == nil {
            phone = try? CHHapticEngine()
            phone?.playsHapticsOnly = true
            phone?.isAutoShutdownEnabled = true
            phone?.resetHandler = { [weak self] in Task { @MainActor in try? self?.phone?.start() } }
        }
        guard let phone else { return false }
        do {
            try phone.start()
            try phone.makePlayer(with: pattern).start(atTime: CHHapticTimeImmediate)
            return true
        } catch {
            return false
        }
        #else
        return false
        #endif
    }

    #if canImport(CoreHaptics) && !os(visionOS)
    private static func tick(_ t: Double, _ intensity: Float, _ sharpness: Float) -> CHHapticEvent {
        CHHapticEvent(eventType: .hapticTransient, parameters: [
            .init(parameterID: .hapticIntensity, value: intensity), .init(parameterID: .hapticSharpness, value: sharpness)], relativeTime: t)
    }

    private static func rumble(_ t: Double, _ d: Double, _ intensity: Float, _ sharpness: Float) -> CHHapticEvent {
        CHHapticEvent(eventType: .hapticContinuous, parameters: [
            .init(parameterID: .hapticIntensity, value: intensity), .init(parameterID: .hapticSharpness, value: sharpness)],
            relativeTime: t, duration: d)
    }

    static func events(_ kind: HapticKind) -> [CHHapticEvent] {
        switch kind {
        case .tap: return [tick(0, 0.4, 0.6)]
        case .hit: return [tick(0, 0.7, 0.5)]
        // A crit: a sharp crack, then the echo of it.
        case .crit: return [tick(0, 1, 1), tick(0.07, 0.6, 0.8), rumble(0.02, 0.12, 0.5, 0.2)]
        // Taking a hit: a dull thud, longer and stronger the more it hurt.
        case .hurt(let share):
            let s = Float(min(1, max(0.15, share * 3)))
            return [rumble(0, 0.08 + Double(s) * 0.2, s, 0.15)]
        case .success: return [tick(0, 0.5, 0.4), tick(0.12, 0.8, 0.7)]
        case .warning: return [tick(0, 0.9, 0.9), tick(0.1, 0.9, 0.9), tick(0.2, 0.9, 0.9)]
        case .heartbeat: return [tick(0, 1, 0.2), tick(0.14, 0.7, 0.1)]
        // A boss: a long, low rumble that swells.
        case .boss: return [rumble(0, 0.6, 0.6, 0.05), rumble(0.6, 0.4, 1, 0.1)]
        }
    }
    #endif
}
