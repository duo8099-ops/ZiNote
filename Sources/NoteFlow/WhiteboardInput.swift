import SwiftUI
import AppKit

struct WhiteboardInput: NSViewRepresentable {
    enum Pointer {
        case down(CGPoint, NSEvent)
        case drag(CGPoint, NSEvent)
        case up(CGPoint, NSEvent)
        case scroll(CGPoint, NSEvent)
        case magnify(CGPoint, NSEvent)
    }

    let pointer: (Pointer) -> Void
    let key: (NSEvent, Bool) -> Bool
    let focus: Int

    func makeNSView(context: Context) -> Surface { Surface() }

    func updateNSView(_ view: Surface, context: Context) {
        view.pointer = pointer
        view.key = key
        if view.focus != focus {
            view.focus = focus
            DispatchQueue.main.async { [weak view] in
                guard let view else { return }
                view.window?.makeFirstResponder(view)
            }
        }
    }

    final class Surface: NSView {
        var pointer: ((Pointer) -> Void)?
        var key: ((NSEvent, Bool) -> Bool)?
        var focus: Int?
        override var isFlipped: Bool { true }
        override var acceptsFirstResponder: Bool { true }

        private func location(_ event: NSEvent) -> CGPoint {
            convert(event.locationInWindow, from: nil)
        }

        override func mouseDown(with event: NSEvent) {
            window?.makeFirstResponder(self)
            pointer?(.down(location(event), event))
        }
        override func mouseDragged(with event: NSEvent) { pointer?(.drag(location(event), event)) }
        override func mouseUp(with event: NSEvent) { pointer?(.up(location(event), event)) }
        override func rightMouseDown(with event: NSEvent) { mouseDown(with: event) }
        override func rightMouseDragged(with event: NSEvent) { mouseDragged(with: event) }
        override func rightMouseUp(with event: NSEvent) { mouseUp(with: event) }
        override func scrollWheel(with event: NSEvent) { pointer?(.scroll(location(event), event)) }
        override func magnify(with event: NSEvent) { pointer?(.magnify(location(event), event)) }

        override func keyDown(with event: NSEvent) {
            if key?(event, true) != true { super.keyDown(with: event) }
        }
        override func keyUp(with event: NSEvent) {
            if key?(event, false) != true { super.keyUp(with: event) }
        }
        override func performKeyEquivalent(with event: NSEvent) -> Bool {
            guard window?.firstResponder === self, event.modifierFlags.contains(.command) else {
                return super.performKeyEquivalent(with: event)
            }
            return key?(event, true) == true || super.performKeyEquivalent(with: event)
        }
    }
}

/// Opens the shape palette on secondary click without intercepting primary clicks and drags.
struct WhiteboardSecondaryClick: NSViewRepresentable {
    let action: () -> Void

    func makeCoordinator() -> Coordinator { Coordinator(action: action) }

    func makeNSView(context: Context) -> NSView {
        let view = NSView()
        let coordinator = context.coordinator
        coordinator.monitor = NSEvent.addLocalMonitorForEvents(matching: [.rightMouseDown, .leftMouseDown]) {
            [weak view, weak coordinator] event in
            let isSecondary = event.type == .rightMouseDown || event.modifierFlags.contains(.control)
            guard isSecondary, let view, let window = view.window, event.window === window,
                  view.bounds.contains(view.convert(event.locationInWindow, from: nil)) else { return event }
            coordinator?.action()
            return nil
        }
        return view
    }

    func updateNSView(_ view: NSView, context: Context) {
        context.coordinator.action = action
    }

    static func dismantleNSView(_ view: NSView, coordinator: Coordinator) {
        if let monitor = coordinator.monitor { NSEvent.removeMonitor(monitor) }
    }

    final class Coordinator {
        var action: () -> Void
        var monitor: Any?

        init(action: @escaping () -> Void) { self.action = action }
    }
}
