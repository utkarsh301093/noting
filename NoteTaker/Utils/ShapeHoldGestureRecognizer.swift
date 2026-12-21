import UIKit

/// Watches pencil (or finger) touches on a canvas without interfering with drawing. Records the
/// stroke's points as it's drawn, and once the pencil has been held still for `holdDuration`
/// (while still touching the screen) asks `onHold` to snap it.
final class ShapeHoldGestureRecognizer: UIGestureRecognizer {
    /// Called after the pencil has been still for `holdDuration`, with the stroke's points so far
    /// (in the view's bounds coordinates). Return true if the stroke was snapped.
    var onHold: (([CGPoint]) -> Bool)?
    /// Fired when the stroke ends; `true` if it was held long enough but hasn't been snapped yet
    /// (fallback in case the hold timer couldn't fire).
    var onStrokeEnded: ((Bool) -> Void)?
    var onStrokeBegan: (() -> Void)?

    static let holdDuration: TimeInterval = 2.0
    /// Movement (screen points) that still counts as holding still.
    static let stillTolerance: CGFloat = 6

    private var trackedTouch: UITouch?
    private var points: [CGPoint] = []
    private var anchor: CGPoint = .zero
    private var anchorTimestamp: TimeInterval = 0
    private var holdTimer: Timer?
    private var didSnap = false

    override init(target: Any?, action: Selector?) {
        super.init(target: target, action: action)
        cancelsTouchesInView = false
        delaysTouchesBegan = false
        delaysTouchesEnded = false
    }

    override func touchesBegan(_ touches: Set<UITouch>, with event: UIEvent) {
        guard trackedTouch == nil, let touch = touches.first else { return }
        trackedTouch = touch
        didSnap = false
        points = [touch.location(in: view)]
        onStrokeBegan?()
        resetAnchor(to: touch)
    }

    override func touchesMoved(_ touches: Set<UITouch>, with event: UIEvent) {
        guard let touch = trackedTouch, touches.contains(touch), !didSnap else { return }
        // Coalesced touches give the full-resolution path between frames.
        for sample in event.coalescedTouches(for: touch) ?? [touch] {
            points.append(sample.location(in: view))
        }
        let location = touch.location(in: view)
        if hypot(location.x - anchor.x, location.y - anchor.y) > Self.stillTolerance {
            resetAnchor(to: touch)
        }
    }

    override func touchesEnded(_ touches: Set<UITouch>, with event: UIEvent) {
        guard let touch = trackedTouch, touches.contains(touch) else { return }
        let heldButNotSnapped = !didSnap && touch.timestamp - anchorTimestamp >= Self.holdDuration
        finishTracking()
        onStrokeEnded?(heldButNotSnapped)
        state = .failed
    }

    override func touchesCancelled(_ touches: Set<UITouch>, with event: UIEvent) {
        guard let touch = trackedTouch, touches.contains(touch) else { return }
        finishTracking()
        onStrokeEnded?(false)
        state = .failed
    }

    override func reset() {
        super.reset()
        finishTracking()
    }

    private func resetAnchor(to touch: UITouch) {
        anchor = touch.location(in: view)
        anchorTimestamp = touch.timestamp
        holdTimer?.invalidate()
        let timer = Timer(timeInterval: Self.holdDuration, repeats: false) { [weak self] _ in
            guard let self = self, self.trackedTouch != nil, !self.didSnap else { return }
            self.didSnap = self.onHold?(self.points) ?? false
        }
        // .common so it fires while UIKit is in touch-tracking run loop mode (pencil still down).
        RunLoop.main.add(timer, forMode: .common)
        holdTimer = timer
    }

    private func finishTracking() {
        holdTimer?.invalidate()
        holdTimer = nil
        trackedTouch = nil
        points = []
    }
}
