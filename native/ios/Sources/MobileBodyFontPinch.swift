import SwiftUI
import UIKit

struct MobileBodyFontPinch: UIGestureRecognizerRepresentable {
    enum Event {
        case began(CGPoint, scale: CGFloat)
        case changed(CGFloat)
        case ended(CGFloat)
        case cancelled
    }

    let enabled: Bool
    let onEvent: (Event) -> Void

    func makeUIGestureRecognizer(context: Context) -> UIPinchGestureRecognizer {
        let recognizer = UIPinchGestureRecognizer()
        recognizer.cancelsTouchesInView = true
        recognizer.isEnabled = enabled
        return recognizer
    }

    func updateUIGestureRecognizer(_ recognizer: UIPinchGestureRecognizer, context: Context) {
        if recognizer.isEnabled != enabled { recognizer.isEnabled = enabled }
    }

    func handleUIGestureRecognizerAction(_ recognizer: UIPinchGestureRecognizer, context: Context) {
        switch recognizer.state {
        case .began: onEvent(.began(context.converter.localLocation, scale: recognizer.scale))
        case .changed: onEvent(.changed(recognizer.scale))
        case .ended: onEvent(.ended(recognizer.scale))
        case .cancelled, .failed: onEvent(.cancelled)
        default: break
        }
    }
}

struct MobileBodyFontResize {
    let anchor: ReadingPosition
    let pivot: UnitPoint
    let originalSize: Double
    var scale: CGFloat

    var previewSize: Double {
        let range = MobileReaderPreferences.fontSizes
        let scaled = originalSize * (scale.isFinite && scale > 0 ? Double(scale) : 1)
        return min(range.upperBound, max(range.lowerBound, scaled))
    }

    var committedSize: Double? {
        let target = previewSize.rounded()
        guard scale.isFinite, scale > 0, abs(scale - 1) >= 0.04, target != originalSize else { return nil }
        return target
    }
}
