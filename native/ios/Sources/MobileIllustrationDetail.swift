import SwiftUI
import UIKit

struct MobileIllustrationRequest: Identifiable {
    let id = UUID()
    let document: ReaderDocument
    let illustration: ReaderIllustration
    var inlineImage: CGImage? = nil
}

struct MobileIllustrationDetail: View {
    let request: MobileIllustrationRequest
    @Environment(\.dismiss) private var dismiss
    @State private var imageForViewport: UIImage?
    @State private var unavailable = false
    @State private var zoom = 1.0
    @State private var zoomRequest: MobileFixedZoom.Request?

    private static let zoomRange = 1.0...4.0

    var body: some View {
        NavigationStack {
            VStack(spacing: 0) {
                Group {
                    if let imageForViewport {
                        NativeComicPage(image: imageForViewport, index: 0, zoom: zoom, request: zoomRequest,
                                        onZoomChanged: { zoom = $0 }, zoomRange: Self.zoomRange,
                                        imageDescription: request.illustration.description,
                                        accessibilityID: "illustration-detail-image")
                    } else if unavailable {
                        ContentUnavailableView("无法显示插图", systemImage: "photo")
                    } else {
                        ProgressView()
                    }
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                if imageForViewport != nil { zoomControls }
            }
            .background(Color(uiColor: .systemBackground))
            .navigationTitle(request.illustration.description)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("关闭") { dismiss() }
                        .keyboardShortcut(.escape, modifiers: [])
                        .accessibilityIdentifier("illustration-detail-close")
                }
            }
        }
        .task(id: request.id, loadImage)
    }

    private var zoomControls: some View {
        HStack(spacing: 12) {
            Button {
                setZoom(zoom / 1.25)
            } label: {
                Image(systemName: "minus.magnifyingglass").frame(minWidth: 44, minHeight: 44)
            }
            .accessibilityLabel("缩小插图")
            .accessibilityIdentifier("illustration-detail-zoom-out")
            .disabled(zoom <= Self.zoomRange.lowerBound + 0.001)

            let percentage = zoom.formatted(.percent.precision(.fractionLength(0)))
            Button(percentage) { setZoom(1) }
                .monospacedDigit()
                .frame(minHeight: 44)
                .accessibilityLabel("适合窗口")
                .accessibilityValue(percentage)
                .accessibilityIdentifier("illustration-detail-fit")

            Button {
                setZoom(zoom * 1.25)
            } label: {
                Image(systemName: "plus.magnifyingglass").frame(minWidth: 44, minHeight: 44)
            }
            .accessibilityLabel("放大插图")
            .accessibilityIdentifier("illustration-detail-zoom-in")
            .disabled(zoom >= Self.zoomRange.upperBound - 0.001)
        }
        .padding(.horizontal)
        .padding(.vertical, 4)
        .frame(maxWidth: .infinity)
        .background(.regularMaterial)
    }

    private func setZoom(_ proposed: Double) {
        let target = min(max(proposed, Self.zoomRange.lowerBound), Self.zoomRange.upperBound)
        zoom = target
        zoomRequest = MobileFixedZoom.Request(relative: target)
    }

    private func loadImage() async {
        if let inline = request.inlineImage {
            imageForViewport = UIImage(cgImage: inline)
        }
        let path = request.illustration.path
        let document = request.document
        let decode = Task.detached(priority: .userInitiated) { document.publicationImage(at: path, maximumPixels: 4096) }
        let decoded = await withTaskCancellationHandler { await decode.value } onCancel: { decode.cancel() }
        guard !Task.isCancelled else { return }
        if let decoded { imageForViewport = UIImage(cgImage: decoded) }
        unavailable = imageForViewport == nil
    }
}
