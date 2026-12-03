import AppKit
import ApplicationServices

let args = Array(CommandLine.arguments.dropFirst())
if args[0] == "chart" {
    var media = CGRect(x: 0, y: 0, width: 600, height: 800)
    let pdf = CGContext(URL(fileURLWithPath: args[1]) as CFURL, mediaBox: &media, nil)!
    for page in 1...3 {
        pdf.beginPDFPage(nil)
        NSGraphicsContext.current = NSGraphicsContext(cgContext: pdf, flipped: false)
        for row in 0..<10 {
            for column in 0..<6 {
                let rect = CGRect(x: column * 100, y: row * 80, width: 100, height: 80)
                let hue = CGFloat(row * 6 + column) / 60
                pdf.setFillColor(NSColor(calibratedHue: hue, saturation: 0.24, brightness: 0.98, alpha: 1).cgColor)
                pdf.fill(rect)
                ("\(page) · \(column),\(row)" as NSString).draw(at: CGPoint(x: rect.midX - 35, y: rect.midY))
            }
        }
        pdf.endPDFPage()
    }
    pdf.closePDF()
    exit(0)
}

let pid = pid_t(args[0])!
let app = AXUIElementCreateApplication(pid)
func value(_ element: AXUIElement, _ key: String) -> CFTypeRef? {
    var result: CFTypeRef?
    AXUIElementCopyAttributeValue(element, key as CFString, &result)
    return result
}
guard NSWorkspace.shared.frontmostApplication?.processIdentifier == pid,
      let focused = value(app, kAXFocusedWindowAttribute) else { exit(4) }
let reader = focused as! AXUIElement
guard (value(reader, kAXIdentifierAttribute) as? String)?.contains("reader-AppWindow") == true else { exit(4) }

func visit(_ element: AXUIElement) {
    let role = value(element, kAXRoleAttribute) as? String
    if args[1] == "bars", role == kAXScrollBarRole,
       let axis = value(element, kAXOrientationAttribute) as? String,
       let position = value(element, kAXValueAttribute) as? NSNumber {
        print(axis, position.doubleValue)
    }
    if args[1] == "press", role == kAXButtonRole,
       value(element, kAXDescriptionAttribute) as? String == args[2] {
        exit(AXUIElementPerformAction(element, kAXPressAction as CFString) == .success ? 0 : 4)
    }
    if args[1] == "zoom", role == kAXSliderRole,
       (value(element, kAXMaxValueAttribute) as? NSNumber)?.doubleValue == 3 {
        var origin = CGPoint.zero
        var size = CGSize.zero
        guard let position = value(element, kAXPositionAttribute), let extent = value(element, kAXSizeAttribute),
              AXValueGetValue(position as! AXValue, .cgPoint, &origin),
              AXValueGetValue(extent as! AXValue, .cgSize, &size) else { exit(4) }
        let point = CGPoint(x: origin.x + 8 + (size.width - 16) * 0.72, y: origin.y + size.height / 2)
        for type in [CGEventType.mouseMoved, .leftMouseDown, .leftMouseUp] {
            var hit: AXUIElement?
            var owner: pid_t = 0
            guard NSWorkspace.shared.frontmostApplication?.processIdentifier == pid,
                  AXUIElementCopyElementAtPosition(AXUIElementCreateSystemWide(), Float(point.x),
                                                   Float(point.y), &hit) == .success,
                  let hit, AXUIElementGetPid(hit, &owner) == .success, owner == pid else { exit(4) }
            let event = CGEvent(mouseEventSource: nil, mouseType: type, mouseCursorPosition: point, mouseButton: .left)!
            event.flags = []
            event.setIntegerValueField(.mouseEventClickState, value: 1)
            event.post(tap: .cgSessionEventTap)
            usleep(50_000)
        }
        exit(0)
    }
    for child in value(element, kAXChildrenAttribute) as? [AXUIElement] ?? [] { visit(child) }
}
visit(reader)
if args[1] != "bars" { exit(3) }
