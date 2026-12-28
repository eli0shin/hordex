import Foundation

/// Touches on the keys, in the order they happened, with a touch-down iOS moved kept back until
/// the finger's real position is known.
///
/// iOS keeps a touch-down inside the screen its window is on (`-[UIWindow
/// _constrainTouchLocationToScene:]`), and only the touch-down: every later sample is where the
/// finger is. After the iPhone Duo opens, iOS sometimes leaves a keyboard as wide as the open
/// phone on the closed phone's screen, and then every tap right of that screen goes down on its
/// last pixel (Record typing logs, iOS 27.3.1: 460.67 on a 655 pt keyboard, over "n", with the
/// right place 8.3 ms later). So such a touch-down waits for the finger's next sample and goes
/// down there. What other fingers do meanwhile waits behind it, so taps keep their order.
@MainActor
final class TouchDownQueue {
    struct Touch: Equatable {
        var phase: TypingLogTouchPhase
        var id: Int
        var sample: TypingLogTouchSample
        /// Where the finger was between the last sample and this one, for swipes.
        var coalesced: [TypingLogTouchSample] = []
    }

    /// The next sample came within 17 ms on a phone; a finger that really is on that pixel and
    /// keeps still sends none.
    static let longestWait: TimeInterval = 0.03

    var deliver: ((Touch) -> Void)?
    /// A touch iOS took away before its real position came: it goes down on no key.
    var drop: ((_ down: Touch, _ cancel: Touch) -> Void)?
    /// Runs its work after a delay; tests run it themselves.
    var schedule: (TimeInterval, @escaping @MainActor () -> Void) -> Void = { delay, work in
        DispatchQueue.main.asyncAfter(deadline: .now() + delay) { MainActor.assumeIsolated(work) }
    }
    var clock: () -> TimeInterval = { ProcessInfo.processInfo.systemUptime }

    private var queue: [(touch: Touch, waits: Bool)] = []

    /// Whether a touch-down at `x` may be one iOS moved: the keyboard is wider than its screen,
    /// and `x` is the screen's last pixel.
    nonisolated static func mayBeMoved(x: CGFloat, keyboardWidth: CGFloat, screenWidth: CGFloat?) -> Bool {
        guard let screenWidth, keyboardWidth > screenWidth + 1 else { return false }
        return x >= screenWidth - 1 && x <= screenWidth
    }

    func add(_ touch: Touch, mayBeMoved: Bool = false) {
        let waits = touch.phase == .began && mayBeMoved
        guard waits || !queue.isEmpty else {
            deliver?(touch)
            return
        }
        queue.append((touch, waits))
        if waits { giveUp(on: touch.id, at: clock() + Self.longestWait) }
        drain()
    }

    func removeAll() {
        queue.removeAll()
    }

    private func drain() {
        while let first = queue.first {
            guard first.waits else {
                queue.removeFirst()
                deliver?(first.touch)
                continue
            }
            guard let next = queue.dropFirst().first(where: { $0.touch.id == first.touch.id })?.touch else { return }
            if next.phase == .cancelled {
                queue.removeAll { $0.touch.id == next.id }
                drop?(first.touch, next)
                continue
            }
            queue.removeFirst()
            var down = first.touch
            down.sample.movedFrom = down.sample.point
            down.sample.point = next.sample.point
            deliver?(down)
        }
    }

    /// No sample came: the finger is taken to be where iOS said. A main thread that was busy past
    /// `due` may still have the sample to hand out, so it gets another turn first.
    private func giveUp(on id: Int, at due: TimeInterval) {
        schedule(max(0, due - clock())) { [weak self] in
            guard let self, let index = self.queue.firstIndex(where: { $0.touch.id == id && $0.waits }) else { return }
            guard self.clock() - due < 0.01 else {
                self.giveUp(on: id, at: self.clock() + Self.longestWait)
                return
            }
            self.queue[index].waits = false
            self.drain()
        }
    }
}
