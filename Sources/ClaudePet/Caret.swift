import AppKit
import ApplicationServices

/// Рамка текстовой каретки в активном поле через Accessibility. Читается только
/// положение каретки (диапазон выделения и его рамка), не текст. В защищённых
/// полях (пароли) не работает.
enum CaretLocator {
    /// Рамка каретки в координатах AppKit; nil — нет активного текстового поля.
    static func caretRect() -> CGRect? {
        guard AXIsProcessTrusted() else { return nil }
        let system = AXUIElementCreateSystemWide()
        AXUIElementSetMessagingTimeout(system, 0.1)
        var focused: CFTypeRef?
        guard AXUIElementCopyAttributeValue(system, kAXFocusedUIElementAttribute as CFString, &focused) == .success,
              let f = focused, CFGetTypeID(f) == AXUIElementGetTypeID() else { return nil }
        let element = unsafeBitCast(f, to: AXUIElement.self)
        AXUIElementSetMessagingTimeout(element, 0.1)
        var pid: pid_t = 0
        if AXUIElementGetPid(element, &pid) == .success, pid == ProcessInfo.processInfo.processIdentifier { return nil }
        // Поля паролей пропускаем совсем.
        var role: CFTypeRef?, subrole: CFTypeRef?
        AXUIElementCopyAttributeValue(element, kAXRoleAttribute as CFString, &role)
        AXUIElementCopyAttributeValue(element, kAXSubroleAttribute as CFString, &subrole)
        if (subrole as? String) == kAXSecureTextFieldSubrole as String || (role as? String) == "AXSecureTextField" { return nil }
        var range: CFTypeRef?
        guard AXUIElementCopyAttributeValue(element, kAXSelectedTextRangeAttribute as CFString, &range) == .success,
              let r = range else { return nil }
        var bounds: CFTypeRef?
        guard AXUIElementCopyParameterizedAttributeValue(element, kAXBoundsForRangeParameterizedAttribute as CFString, r, &bounds) == .success,
              let b = bounds, CFGetTypeID(b) == AXValueGetTypeID() else { return nil }
        var rect = CGRect.zero
        guard AXValueGetValue(unsafeBitCast(b, to: AXValue.self), .cgRect, &rect),
              rect.height > 4, rect.height < 80, rect.minX > 0 || rect.minY > 0 else { return nil }
        // AX считает от верхнего края главного экрана, AppKit — от нижнего.
        let primaryHeight = NSScreen.screens.first?.frame.height ?? 0
        return CGRect(x: rect.minX, y: primaryHeight - rect.maxY, width: max(rect.width, 1), height: rect.height)
    }
}
