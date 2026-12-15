import AppKit
import SwiftUI

enum PointerCursor {
    case `default`
    case grabIdle
    case grabActive
    case columnResize
}

struct _PointerCursorModifier: ViewModifier {
    let cursor: PointerCursor
    @ViewBuilder
    func body(content: Content) -> some View {
        if #available(macOS 15.0, *) {
            switch cursor {
            case .default:
                content.pointerStyle(.default)
            case .grabIdle:
                content.pointerStyle(.grabIdle)
            case .grabActive:
                content.pointerStyle(.grabActive)
            case .columnResize:
                content.pointerStyle(.columnResize)
            }
        } else {
            content
        }
    }
}

/// A resize direction that works on macOS 14, where `NSCursor.FrameResizePosition` does not exist.
enum ResizeCursorPosition {
    case topLeft, top, topRight, right, bottomRight, bottom, bottomLeft, left
}

extension NSCursor {
    static func compatResize(position: ResizeCursorPosition) -> NSCursor {
        if #available(macOS 15.0, *) {
            let mapped: FrameResizePosition
            switch position {
            case .topLeft: mapped = .topLeft
            case .top: mapped = .top
            case .topRight: mapped = .topRight
            case .right: mapped = .right
            case .bottomRight: mapped = .bottomRight
            case .bottom: mapped = .bottom
            case .bottomLeft: mapped = .bottomLeft
            case .left: mapped = .left
            }
            return .frameResize(position: mapped, directions: [.inward, .outward])
        }
        switch position {
        case .top, .bottom: return .resizeUpDown
        case .left, .right: return .resizeLeftRight
        case .topLeft, .topRight, .bottomLeft, .bottomRight: return .crosshair
        }
    }
}
