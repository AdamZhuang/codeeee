import AppKit
import CodeViewerCore
import SwiftUI

private final class PointingHandCursorNSView: NSView {
    var isCursorEnabled: Bool = true {
        didSet {
            guard oldValue != isCursorEnabled else { return }
            window?.invalidateCursorRects(for: self)
        }
    }

    override func hitTest(_ point: NSPoint) -> NSView? {
        nil
    }

    override func layout() {
        super.layout()
        window?.invalidateCursorRects(for: self)
    }

    override func resetCursorRects() {
        discardCursorRects()
        guard isCursorEnabled, bounds.width > 0, bounds.height > 0 else { return }
        addCursorRect(bounds, cursor: .pointingHand)
    }

    override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        window?.invalidateCursorRects(for: self)
    }

    override func viewWillMove(toWindow newWindow: NSWindow?) {
        if newWindow == nil, window != nil {
            discardCursorRects()
            if NSCursor.current == NSCursor.pointingHand {
                NSCursor.arrow.set()
            }
        }
        super.viewWillMove(toWindow: newWindow)
    }
}

private struct PointingHandCursorRepresentable: NSViewRepresentable {
    let isEnabled: Bool

    func makeNSView(context: Context) -> PointingHandCursorNSView {
        let view = PointingHandCursorNSView(frame: .zero)
        view.isCursorEnabled = isEnabled
        return view
    }

    func updateNSView(_ nsView: PointingHandCursorNSView, context: Context) {
        nsView.isCursorEnabled = isEnabled
        nsView.window?.invalidateCursorRects(for: nsView)
    }

    static func dismantleNSView(_ nsView: PointingHandCursorNSView, coordinator: ()) {
        nsView.discardCursorRects()
        if NSCursor.current == NSCursor.pointingHand {
            NSCursor.arrow.set()
        }
    }
}

extension View {
    func pointingHandCursor(_ enabled: Bool = true) -> some View {
        overlay {
            PointingHandCursorRepresentable(isEnabled: enabled)
                .allowsHitTesting(false)
        }
    }

    func interactiveRowContainer(
        palette: ThemePalette,
        isSelected: Bool,
        isHovered: Bool,
        cornerRadius: CGFloat = 5
    ) -> some View {
        background(
            RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
                .fill(
                    isSelected
                        ? palette.selectionFill
                        : (isHovered ? palette.hoverFill : Color.clear)
                )
        )
        .overlay(
            RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
                .stroke(
                    isSelected && isHovered
                        ? palette.accent.opacity(0.65)
                        : (isSelected
                            ? palette.accent.opacity(0.3)
                            : (isHovered ? palette.border : Color.clear)),
                    lineWidth: 1
                )
        )
        .contentShape(Rectangle())
        .animation(.easeOut(duration: 0.1), value: isHovered)
    }
}

struct CompactHoverIconButton: View {
    let systemName: String
    let palette: ThemePalette
    let helpText: String
    var iconSize: CGFloat = 10
    var frameSize: CGFloat = 22
    let action: () -> Void

    @State private var isHovered = false

    var body: some View {
        Button(action: action) {
            Image(systemName: systemName)
                .font(.system(size: iconSize, weight: .semibold))
                .foregroundStyle(isHovered ? palette.primaryText : palette.secondaryText)
                .frame(width: frameSize, height: frameSize)
                .background(
                    RoundedRectangle(cornerRadius: 5, style: .continuous)
                        .fill(isHovered ? palette.hoverFill : Color.clear)
                )
                .overlay(
                    RoundedRectangle(cornerRadius: 5, style: .continuous)
                        .stroke(isHovered ? palette.border.opacity(0.8) : Color.clear, lineWidth: 1)
                )
        }
        .buttonStyle(.plain)
        .onHover { hovering in
            isHovered = hovering
        }
        .pointingHandCursor()
        .animation(.easeOut(duration: 0.1), value: isHovered)
        .help(helpText)
    }
}
