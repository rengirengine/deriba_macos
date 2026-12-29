import Combine
import SwiftUI

/// Holds the window of a view, for views that resize the window or react when it closes.
final class WindowBox {
    weak var window: NSWindow?
}

extension View {
    /// Sets `isOpen` to false while the window of the view is closed or in the Dock. SwiftUI can keep the
    /// views of a closed window.
    func windowIsOpen(_ isOpen: Binding<Bool>) -> some View {
        modifier(WindowState(isOpen: isOpen))
    }

    /// Runs the action while the window of the view is open. A plain `task` would continue after the window
    /// has closed.
    func taskInOpenWindow(_ action: @escaping @MainActor () async -> Void) -> some View {
        modifier(TaskInOpenWindow(action: action))
    }
}

private struct TaskInOpenWindow: ViewModifier {
    let action: @MainActor () async -> Void
    @State private var isOpen = true

    func body(content: Content) -> some View {
        content
            .windowIsOpen($isOpen)
            .task(id: isOpen) {
                if isOpen {
                    await action()
                }
            }
    }
}

private struct WindowState: ViewModifier {
    @Binding var isOpen: Bool
    @State private var box = WindowBox()

    /// The value of `isOpen` after each notification.
    private static let changes: [(name: Notification.Name, isOpen: Bool)] = [
        (NSWindow.willCloseNotification, false), (NSWindow.didMiniaturizeNotification, false),
        (NSWindow.didDeminiaturizeNotification, true), (NSWindow.didBecomeKeyNotification, true),
    ]

    func body(content: Content) -> some View {
        content
            .background(WindowReader(box: box))
            .onReceive(Publishers.MergeMany(Self.changes.map { change in
                NotificationCenter.default.publisher(for: change.name).map { notification in (notification.object, change.isOpen) }
            })) { window, isOpen in
                if window as? NSWindow === box.window, box.window != nil {
                    self.isOpen = isOpen
                }
            }
    }
}

/// An invisible background view that stores its window in `box`.
struct WindowReader: NSViewRepresentable {
    let box: WindowBox

    func makeNSView(context: Context) -> ReaderView {
        let view = ReaderView()
        view.box = box
        return view
    }

    func updateNSView(_ view: ReaderView, context: Context) {
        view.box = box
        box.window = view.window
    }

    final class ReaderView: NSView {
        var box: WindowBox?

        override func viewDidMoveToWindow() {
            super.viewDidMoveToWindow()
            box?.window = window
        }
    }
}
