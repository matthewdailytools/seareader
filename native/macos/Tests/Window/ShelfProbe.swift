import AppKit
import ApplicationServices

// Inspect only the isolated process passed by shelf_window.py.
let args = Array(CommandLine.arguments.dropFirst())
guard args.count >= 2, let pid = pid_t(args[0]), AXIsProcessTrusted() else {
    fputs("Expected PID and action. Enable Accessibility for the test terminal.\n", stderr)
    exit(2)
}
let application = AXUIElementCreateApplication(pid)

func attribute(_ element: AXUIElement, _ name: String) -> AnyObject? {
    var value: CFTypeRef?
    AXUIElementCopyAttributeValue(element, name as CFString, &value)
    return value
}

func buttons(_ element: AXUIElement, depth: Int = 0) -> [(String, AXUIElement)] {
    guard depth < 24 else { return [] }
    let children = attribute(element, kAXChildrenAttribute) as? [AXUIElement] ?? []
    if attribute(element, kAXRoleAttribute) as? String == kAXButtonRole,
       let label = attribute(element, kAXDescriptionAttribute) as? String {
        return [(label, element)]
    }
    return children.flatMap { buttons($0, depth: depth + 1) }
}

if args[1] == "quit" {
    NSRunningApplication(processIdentifier: pid)?.terminate()
    exit(0)
}
guard let windows = attribute(application, kAXWindowsAttribute) as? [AXUIElement],
      let library = windows.first(where: { attribute($0, kAXIdentifierAttribute) as? String == "library" })
else { exit(3) }

switch args[1] {
case "show":
    NSRunningApplication(processIdentifier: pid)?.activate()
    AXUIElementPerformAction(library, kAXRaiseAction as CFString)
    var origin = CGPoint(x: 30, y: 42)
    AXUIElementSetAttributeValue(library, kAXPositionAttribute as CFString, AXValueCreate(.cgPoint, &origin)!)
    var size = CGSize(width: args.count == 3 ? Double(args[2]) ?? 1200 : 1200, height: 800)
    AXUIElementSetAttributeValue(library, kAXSizeAttribute as CFString, AXValueCreate(.cgSize, &size)!)
case "press":
    guard args.count == 3, let button = buttons(library).first(where: { $0.0 == args[2] }),
          AXUIElementPerformAction(button.1, kAXPressAction as CFString) == .success else { exit(4) }
case "focus":
    guard args.count == 3, let button = buttons(library).first(where: { $0.0 == args[2] }),
          AXUIElementSetAttributeValue(button.1, kAXFocusedAttribute as CFString, kCFBooleanTrue) == .success else { exit(4) }
case "focused":
    guard let element = attribute(application, kAXFocusedUIElementAttribute) else { exit(3) }
    print(attribute(element as! AXUIElement, kAXDescriptionAttribute) as? String ?? "")
case "key":
    guard args.count == 3, let code = CGKeyCode(args[2]) else { exit(4) }
    for down in [true, false] {
        guard NSWorkspace.shared.frontmostApplication?.processIdentifier == pid,
              let focused = attribute(application, kAXFocusedWindowAttribute),
              CFEqual(focused, library) else { exit(4) }
        guard let event = CGEvent(keyboardEventSource: nil, virtualKey: code, keyDown: down) else { exit(4) }
        event.flags = []
        event.post(tap: .cgSessionEventTap)
        usleep(40_000)
    }
case "frames":
    for (name, button) in buttons(library) where name.hasPrefix("继续阅读 · ") {
        guard let raw = attribute(button, kAXPositionAttribute) else { exit(5) }
        var point = CGPoint.zero
        guard AXValueGetValue(raw as! AXValue, .cgPoint, &point) else { exit(5) }
        print(Int(point.x), Int(point.y))
    }
case "reader":
    guard let reader = windows.first(where: {
        (attribute($0, kAXIdentifierAttribute) as? String)?.contains("reader-AppWindow") == true
    }) else { exit(3) }
    print(attribute(reader, kAXTitleAttribute) as? String ?? "")
    if args.count == 3, args[2] == "close" {
        guard let close = attribute(reader, kAXCloseButtonAttribute),
              AXUIElementPerformAction(close as! AXUIElement, kAXPressAction as CFString) == .success else { exit(4) }
    }
case "title":
    print(attribute(library, kAXTitleAttribute) as? String ?? "")
case "list":
    for (name, _) in buttons(library) { print(name) }
default:
    exit(2)
}
