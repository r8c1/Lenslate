import AppKit
import ApplicationServices
import Carbon.HIToolbox

enum SelectionFailure: Error, Equatable {
    case permission, protected, empty, unsupported, changed, language, timeout

    var message: String {
        switch self {
        case .permission: return "请在「隐私与安全性 → 辅助功能」中允许译镜。返回原应用，重新选中英文后再试。若仍未生效，请退出并重新打开译镜。"
        case .protected: return "受保护的输入区域，已停止取词。"
        case .empty: return "没有选中文字。请先在原应用中选中英文，再使用划词翻译。"
        case .unsupported: return "无法获取选中文字。请重新选择，图片或扫描件可手动框选。"
        case .changed: return "前台应用或选区已变化，请重新选中英文。"
        case .language: return "Apple 离线翻译需要英中语言包，请在译镜首页下载后重试。"
        case .timeout: return "处理超时，请缩短选区后重试。"
        }
    }
    var offersCapture: Bool { self == .empty || self == .unsupported }
}

struct SelectedText: Sendable {
    let text: String
    // AX screen coordinates are in points with the origin at the top left
    // of the primary display. Do not multiply by the display scale factor.
    let bounds: CGRect?
}

// The adapter exposes only the selection. Never read a control's full value,
// search sibling elements or use the clipboard as a fallback.
protocol SelectionSource {
    func checkFocus() throws
    func range() -> CFRange?
    func selectedText(in range:CFRange?) -> String?
    func bounds(for range:CFRange?) -> CGRect?
}

enum SelectionReader {
    static func read(_ source:some SelectionSource) throws -> SelectedText {
        try source.checkFocus()
        let range = source.range()
        if let range, range.length <= 0 || range.location < 0 { throw SelectionFailure.empty }
        guard let text = source.selectedText(in:range) else { throw SelectionFailure.unsupported }
        guard !text.trimmingCharacters(in:.whitespacesAndNewlines).isEmpty else { throw SelectionFailure.empty }
        let bounds = source.bounds(for:range)
        try source.checkFocus()
        if let range {
            guard let latest = source.range(), latest.location == range.location,
                  latest.length == range.length else { throw SelectionFailure.changed }
        }
        return SelectedText(text:text,bounds:bounds)
    }

    // AX messaging is synchronous. Keep it off the UI thread and bind every
    // call to the application that was frontmost at the user's invocation.
    static func frontSelection(pid:pid_t) async throws -> SelectedText {
        try Task.checkCancellation()
        guard AXIsProcessTrusted() else { throw SelectionFailure.permission }
        guard !IsSecureEventInputEnabled() else { throw SelectionFailure.protected }
        // Some browsers create the accessibility tree on the first AX query.
        // Wait briefly for the focused element, without enabling monitoring.
        let app = AXUIElementCreateApplication(pid)
        AXUIElementSetMessagingTimeout(app,0.4)
        _ = FocusedSelection.attribute(app,kAXRoleAttribute)
        for attempt in 0...5 {
            try Task.checkCancellation()
            guard FocusedSelection.attribute(app,kAXFrontmostAttribute) as? Bool == true else {
                throw SelectionFailure.changed
            }
            if let source = FocusedSelection(pid:pid,app:app) { return try read(source) }
            if attempt < 5 { try await Task.sleep(for:.milliseconds(120)) }
        }
        throw SelectionFailure.unsupported
    }
}

private final class FocusedSelection: SelectionSource {
    private let app: AXUIElement
    private let element: AXUIElement
    private let pid: pid_t
    private var webArea: AXUIElement?
    private var marker: CFTypeRef?

    init?(pid:pid_t,app:AXUIElement) {
        guard pid > 0, pid != getpid(), let focused = Self.element(app,kAXFocusedUIElementAttribute) else { return nil }
        self.pid = pid
        self.app = app
        AXUIElementSetMessagingTimeout(focused,0.4)
        self.element = focused
    }

    static func attribute(_ target:AXUIElement,_ name:String) -> CFTypeRef? {
        var value: CFTypeRef?
        guard AXUIElementCopyAttributeValue(target,name as CFString,&value) == .success else { return nil }
        return value
    }
    private static func element(_ target:AXUIElement,_ name:String) -> AXUIElement? {
        guard let value = attribute(target,name), CFGetTypeID(value) == AXUIElementGetTypeID() else { return nil }
        return (value as! AXUIElement)
    }

    func checkFocus() throws {
        try Task.checkCancellation()
        guard !IsSecureEventInputEnabled() else { throw SelectionFailure.protected }
        var owner: pid_t = 0
        guard AXUIElementGetPid(element,&owner) == .success, owner == pid,
              Self.attribute(app,kAXFrontmostAttribute) as? Bool == true,
              let current = Self.element(app,kAXFocusedUIElementAttribute), CFEqual(current,element) else {
            throw SelectionFailure.changed
        }
        var node: AXUIElement? = element
        for _ in 0..<6 {
            guard let target = node else { break }
            guard let role = Self.attribute(target,kAXRoleAttribute) as? String else {
                throw SelectionFailure.unsupported
            }
            let subrole = Self.attribute(target,kAXSubroleAttribute) as? String
            if role == kAXSecureTextFieldSubrole || subrole == kAXSecureTextFieldSubrole ||
                Self.attribute(target,"AXProtectedContent") as? Bool == true {
                throw SelectionFailure.protected
            }
            // A web page often exposes a text marker instead of an integer
            // range. Only use the focused web area or its non-editable child.
            if role == "AXWebArea", webArea == nil { webArea = target }
            if role == kAXTextFieldRole || role == kAXTextAreaRole { break }
            if role == kAXWindowRole || role == kAXApplicationRole { break }
            node = Self.element(target,kAXParentAttribute)
        }
    }

    func range() -> CFRange? {
        guard let value = Self.attribute(element,kAXSelectedTextRangeAttribute),
              CFGetTypeID(value) == AXValueGetTypeID() else { return nil }
        var range = CFRange()
        return AXValueGetValue(value as! AXValue,.cfRange,&range) ? range : nil
    }
    private func query(_ name:String, range:CFRange) -> CFTypeRef? {
        var range = range
        var result: CFTypeRef?
        guard let argument = AXValueCreate(.cfRange,&range),
              AXUIElementCopyParameterizedAttributeValue(element,name as CFString,argument,&result) == .success
        else { return nil }
        return result
    }
    func selectedText(in range:CFRange?) -> String? {
        if let text = Self.attribute(element,kAXSelectedTextAttribute) as? String { return text }
        if let range { return query(kAXStringForRangeParameterizedAttribute,range:range) as? String }
        guard let webArea, let marker = Self.attribute(webArea,"AXSelectedTextMarkerRange") else { return nil }
        self.marker = marker
        return markerQuery("AXStringForTextMarkerRange") as? String
    }
    private func markerQuery(_ name:String) -> CFTypeRef? {
        guard let webArea, let marker = marker ?? Self.attribute(webArea,"AXSelectedTextMarkerRange") else { return nil }
        var result:CFTypeRef?
        guard AXUIElementCopyParameterizedAttributeValue(webArea,name as CFString,marker,&result) == .success
        else { return nil }
        return result
    }
    func bounds(for range:CFRange?) -> CGRect? {
        let geometry = range.flatMap { query(kAXBoundsForRangeParameterizedAttribute,range:$0) }
            ?? markerQuery("AXBoundsForTextMarkerRange")
        guard let value = geometry, CFGetTypeID(value) == AXValueGetTypeID() else { return nil }
        var box = CGRect.zero
        return AXValueGetValue(value as! AXValue,.cgRect,&box) ? box : nil
    }
}

struct SelectionAnchor {
    let rect: CGRect
    let screen: CGRect

    init(bounds:CGRect?, mouse:CGPoint, primaryTop:CGFloat, screens:[CGRect]) {
        let fallback = screens.first(where:{ $0.contains(mouse) }) ?? screens.first ??
            CGRect(origin:.zero,size:CGSize(width:800,height:600))
        if let b = bounds, !b.isEmpty, !b.isInfinite, b.minX.isFinite, b.maxY.isFinite {
            let box = CGRect(x:b.minX,y:primaryTop-b.maxY,width:b.width,height:b.height)
            func area(_ screen:CGRect) -> CGFloat {
                let overlap = screen.intersection(box)
                return overlap.width * overlap.height
            }
            if let best = screens.max(by:{ area($0) < area($1) }), area(best) > 0 {
                screen = best
                rect = best.intersection(box)
                return
            }
        }
        rect = CGRect(origin:mouse,size:.zero)
        screen = fallback
    }

    func frame(size:CGSize,avoiding pin:CGRect? = nil) -> CGRect {
        let safe = screen.insetBy(dx:8,dy:8)
        let w = min(size.width,safe.width), h = min(size.height,safe.height)
        let x = min(max(safe.minX,rect.midX-w/2),safe.maxX-w)
        let below = rect.minY-h-10, above = rect.maxY+10
        let y = below >= safe.minY || above+h > safe.maxY && rect.midY > safe.midY ? below : above
        let initial = CGRect(x:x,y:min(max(safe.minY,y),safe.maxY-h),width:w,height:h)
        guard let pin, pin.intersects(initial) else { return initial }
        let alternatives = [
            CGRect(x:x,y:y == below ? above : below,width:w,height:h),
            CGRect(x:pin.maxX+8,y:initial.minY,width:w,height:h),
            CGRect(x:pin.minX-w-8,y:initial.minY,width:w,height:h),
            CGRect(x:x,y:pin.minY-h-8,width:w,height:h),
            CGRect(x:x,y:pin.maxY+8,width:w,height:h)
        ]
        return alternatives.first { safe.contains($0) && !$0.intersects(pin) && !$0.intersects(rect) } ?? initial
    }
}
