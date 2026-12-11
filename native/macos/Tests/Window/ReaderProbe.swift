import AppKit
import ApplicationServices

// Only drive the isolated reader launched by reader_window.py.
let args = Array(CommandLine.arguments.dropFirst())
guard args.count >= 2, let pid = pid_t(args[0]), AXIsProcessTrusted() else {
    fputs("Expected a running test process and Accessibility permission for the terminal.\n", stderr)
    exit(2)
}
guard let process = NSRunningApplication(processIdentifier: pid) else { exit(3) }
let app = AXUIElementCreateApplication(pid)

func attribute(_ element: AXUIElement, _ key: String) -> AnyObject? {
    var value: CFTypeRef?
    AXUIElementCopyAttributeValue(element, key as CFString, &value)
    return value
}

func text(_ element: AXUIElement, _ key: String) -> String {
    attribute(element, key) as? String ?? ""
}

func frame(_ element: AXUIElement) -> CGRect? {
    guard let position = attribute(element, kAXPositionAttribute),
          let size = attribute(element, kAXSizeAttribute) else { return nil }
    var rect = CGRect.zero
    guard AXValueGetValue(position as! AXValue, .cgPoint, &rect.origin),
          AXValueGetValue(size as! AXValue, .cgSize, &rect.size) else { return nil }
    return rect
}

func inspect(_ element: AXUIElement, viewport: CGRect? = nil, depth: Int = 0) {
    guard depth < 29 else { return }
    let role = text(element, kAXRoleAttribute)
    let visible = role == "AXWebArea" ? frame(element) : viewport
    if role == kAXButtonRole {
        let label = text(element, kAXDescriptionAttribute)
        if label.hasPrefix("阅读位置") { print(label) }
    } else if role == kAXStaticTextRole, let visible, let point = frame(element)?.origin,
              visible.contains(point) {
        let value = text(element, kAXValueAttribute)
        if let word = value.split(separator: " ").first, word.count == 2, let marker = Int(word) { print(marker) }
    }
    for child in attribute(element, kAXChildrenAttribute) as? [AXUIElement] ?? [] {
        inspect(child, viewport: visible, depth: depth + 1)
    }
}

func descendants(_ element: AXUIElement, depth: Int = 0) -> [AXUIElement] {
    guard depth < 29 else { return [] }
    let children = attribute(element, kAXChildrenAttribute) as? [AXUIElement] ?? []
    return [element] + children.flatMap { descendants($0, depth: depth + 1) }
}

let windows = attribute(app, kAXWindowsAttribute) as? [AXUIElement] ?? []
if args[1] == "quit" {
    process.terminate()
    exit(0)
}
if args[1] == "open" {
    // The initial SwiftUI scene may not yet be exposed in the accessibility tree.
    process.activate()
    let event = NSAppleEventDescriptor(
        eventClass: AEEventClass(kCoreEventClass), eventID: AEEventID(kAEOpenDocuments),
        targetDescriptor: NSAppleEventDescriptor(processIdentifier: pid),
        returnID: AEReturnID(kAutoGenerateReturnID), transactionID: AETransactionID(kAnyTransactionID))
    let files = NSAppleEventDescriptor.list()
    files.insert(NSAppleEventDescriptor(fileURL: URL(fileURLWithPath: args[2])), at: 1)
    event.setParam(files, forKeyword: AEKeyword(keyDirectObject))
    do {
        try event.sendEvent(options: [.noReply], timeout: 5)
    } catch let error as NSError where error.domain == NSOSStatusErrorDomain && error.code == -600 {
        // LaunchServices can see the PID before the process can receive an Apple event.
        exit(3)
    } catch {
        fputs("Unable to open the fixture: \(error)\n", stderr)
        exit(4)
    }
    exit(0)
}
if args[1] == "library-all" || args[1] == "resume" {
    process.activate()
    guard let library = windows.first(where: { text($0, kAXIdentifierAttribute) == "library" }) else { exit(3) }
    let target = descendants(library).first {
        guard text($0, kAXRoleAttribute) == kAXButtonRole else { return false }
        let label = text($0, kAXDescriptionAttribute)
        if args[1] == "library-all" { return label == "全部书籍" }
        guard args.count == 3 else { return false }
        return label == args[2] || label.contains(args[2] + "、")
    }
    guard let target else { exit(3) }
    guard AXUIElementPerformAction(target, kAXPressAction as CFString) == .success else { exit(4) }
    exit(0)
}
guard let reader = windows.first(where: { text($0, kAXIdentifierAttribute).contains("reader-AppWindow") }),
      let rect = frame(reader) else { exit(3) }
let point = CGPoint(x: rect.midX, y: rect.midY)

func send(_ event: CGEvent) {
    guard NSWorkspace.shared.frontmostApplication?.processIdentifier == pid,
          let focused = attribute(app, kAXFocusedWindowAttribute), CFEqual(focused, reader) else {
        fputs("Test reader lost foreground focus.\n", stderr)
        exit(4)
    }
    // Session dispatch lets AppKit route phased scrolling and page keys to the focused window.
    let windows = CGWindowListCopyWindowInfo([.optionOnScreenOnly, .excludeDesktopElements],
                                             kCGNullWindowID) as? [[String: Any]] ?? []
    let hit = windows.first { window in
        guard window[kCGWindowLayer as String] as? Int == 0,
              let bounds = window[kCGWindowBounds as String] as? NSDictionary,
              let frame = CGRect(dictionaryRepresentation: bounds) else { return false }
        return frame.contains(point)
    }
    guard hit?[kCGWindowOwnerPID as String] as? pid_t == pid else {
        fputs("Another window covers the test reader.\n", stderr)
        exit(4)
    }
    event.post(tap: .cgSessionEventTap)
}

func wheel(_ phase: Int64, _ momentum: Int64, _ delta: Int32) {
    let event = CGEvent(scrollWheelEvent2Source: nil, units: .pixel, wheelCount: 2,
                        wheel1: delta, wheel2: 0, wheel3: 0)!
    event.location = point
    event.setIntegerValueField(.scrollWheelEventIsContinuous, value: 1)
    event.setIntegerValueField(.scrollWheelEventScrollPhase, value: phase)
    event.setIntegerValueField(.scrollWheelEventMomentumPhase, value: momentum)
    send(event)
    usleep(42_000)
}

switch args[1] {
case "size":
    process.activate()
    AXUIElementPerformAction(reader, kAXRaiseAction as CFString)
    var origin = CGPoint(x: 30, y: 42)
    var size = CGSize(width: Double(args[2])!, height: 780)
    AXUIElementSetAttributeValue(reader, kAXPositionAttribute as CFString, AXValueCreate(.cgPoint, &origin)!)
    guard AXUIElementSetAttributeValue(reader, kAXSizeAttribute as CFString,
                                       AXValueCreate(.cgSize, &size)!) == .success else { exit(4) }
case "read":
    print(Int(rect.width))
    inspect(reader)
case "markers":
    for element in descendants(reader) {
        let role = text(element, kAXRoleAttribute)
        if role == kAXButtonRole {
            let label = text(element, kAXDescriptionAttribute)
            if label.hasPrefix("阅读位置") { print(label) }
        } else if (role == kAXTextAreaRole || role == kAXStaticTextRole),
                  let bounds = frame(element), rect.intersects(bounds) {
            let value = text(element, kAXValueAttribute)
            if !value.isEmpty { print(value) }
        }
    }
case "horizontal-bounds":
    for marker in args.dropFirst(2) {
        guard let element = descendants(reader).first(where: {
            text($0, kAXRoleAttribute) == kAXTextAreaRole && text($0, kAXValueAttribute).contains(marker)
        }), let area = frame(element) else { exit(3) }
        let match = (text(element, kAXValueAttribute) as NSString).range(of: marker)
        var range = CFRange(location: match.location, length: match.length)
        guard let value = AXValueCreate(.cfRange, &range) else { exit(4) }
        var output: CFTypeRef?
        guard AXUIElementCopyParameterizedAttributeValue(element, kAXBoundsForRangeParameterizedAttribute as CFString,
                                                         value, &output) == .success, let output else { exit(3) }
        var bounds = CGRect.zero
        guard AXValueGetValue(output as! AXValue, .cgRect, &bounds), bounds.width > 0 else { exit(3) }
        print("\(marker)\t\(bounds.minX)\t\(area.width)")
    }
case "press":
    guard let button = descendants(reader).first(where: {
        text($0, kAXRoleAttribute) == kAXButtonRole &&
        (text($0, kAXDescriptionAttribute) == args[2] || text($0, kAXTitleAttribute) == args[2])
    }) else { exit(3) }
    guard AXUIElementPerformAction(button, kAXPressAction as CFString) == .success else { exit(4) }
case "close":
    guard let close = attribute(reader, kAXCloseButtonAttribute),
          AXUIElementPerformAction(close as! AXUIElement, kAXPressAction as CFString) == .success else { exit(4) }
case "key":
    for down in [true, false] {
        let event = CGEvent(keyboardEventSource: nil, virtualKey: CGKeyCode(args[2])!, keyDown: down)!
        event.flags = []
        send(event)
    }
case "wheel":
    let delta = Int32(args[2])!
    send(CGEvent(mouseEventSource: nil, mouseType: .mouseMoved, mouseCursorPosition: point, mouseButton: .left)!)
    wheel(1, 0, 0)
    for _ in 0..<4 { wheel(2, 0, delta) }
    wheel(args[3] == "cancel" ? 8 : 4, 0, 0)
    if args[3] == "momentum" {
        wheel(0, 1, delta)
        wheel(0, 2, delta)
        wheel(0, 3, 0)
    }
default:
    exit(2)
}
