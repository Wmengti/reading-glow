import AppKit

/// Polls the public global mouse-button state to detect a drag without asking
/// for the separate Input Monitoring permission. Once the left button is
/// released, it reads the current selection and starts translation. The
/// selection path is independent from the ⌥⌘T fallback hot key.
@MainActor
final class SelectionWatcher {
    var onSelectedText: ((String) -> Void)?
    var onMouseDown: ((NSPoint) -> Void)?

    private var timer: Timer?
    private var wasLeftButtonPressed = false
    private var mouseDownPoint: NSPoint?
    private var didDrag = false
    private var pendingRead: DispatchWorkItem?

    func start() {
        guard timer == nil else { return }

        let timer = Timer(timeInterval: 0.025, repeats: true) { [weak self] _ in
            Task { @MainActor [weak self] in
                self?.pollMouse()
            }
        }
        self.timer = timer
        RunLoop.main.add(timer, forMode: .common)
    }

    func stop() {
        pendingRead?.cancel()
        timer?.invalidate()
        timer = nil
    }

    private func pollMouse() {
        let isLeftButtonPressed = (NSEvent.pressedMouseButtons & 1) != 0
        let point = NSEvent.mouseLocation

        if isLeftButtonPressed, !wasLeftButtonPressed {
            pendingRead?.cancel()
            mouseDownPoint = point
            didDrag = false
            onMouseDown?(point)
        } else if isLeftButtonPressed, let mouseDownPoint {
            let distance = hypot(point.x - mouseDownPoint.x, point.y - mouseDownPoint.y)
            if distance >= 6 {
                didDrag = true
            }
        } else if !isLeftButtonPressed, wasLeftButtonPressed {
            if didDrag {
                readSelectionAfterMouseSettles()
            }
            mouseDownPoint = nil
            didDrag = false
        }

        wasLeftButtonPressed = isLeftButtonPressed
    }

    private func readSelectionAfterMouseSettles() {
        pendingRead?.cancel()
        let read = DispatchWorkItem { [weak self] in
            SelectionReader.readSelectionAfterDrag { text in
                guard let text, !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
                    return
                }
                self?.onSelectedText?(text)
            }
        }
        pendingRead = read
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.08, execute: read)
    }

    deinit {
        timer?.invalidate()
    }
}
