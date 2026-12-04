import AppKit
import SwiftUI

/// Routes Return to the page while the title field owns the window's text editor.
struct TitleReturnHandler: NSViewRepresentable {
    let submit: (String) -> Bool

    func makeCoordinator() -> Coordinator { Coordinator(submit: submit) }

    func makeNSView(context: Context) -> NSView {
        let view = NSView()
        let coordinator = context.coordinator
        coordinator.monitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { [weak view, weak coordinator] event in
            guard event.keyCode == 36 || event.keyCode == 76,
                  event.modifierFlags.intersection([.command, .control, .option, .shift]).isEmpty,
                  let window = view?.window, event.window === window,
                  let editor = window.firstResponder as? NSTextView, editor.isFieldEditor,
                  !editor.hasMarkedText(), coordinator?.submit(editor.string) == true else { return event }
            return nil
        }
        return view
    }

    func updateNSView(_ view: NSView, context: Context) {
        context.coordinator.submit = submit
    }

    static func dismantleNSView(_ view: NSView, coordinator: Coordinator) {
        if let monitor = coordinator.monitor { NSEvent.removeMonitor(monitor) }
    }

    final class Coordinator {
        var submit: (String) -> Bool
        var monitor: Any?

        init(submit: @escaping (String) -> Bool) { self.submit = submit }
    }
}
