import CoreMedia
import Foundation
import ScreenCaptureKit

/// Captures the main display with ScreenCaptureKit and hands complete frames to `onFrame`.
public final class ScreenCapturer: NSObject, SCStreamOutput, SCStreamDelegate {
    private var stream: SCStream?
    private let queue = DispatchQueue(label: "capture", qos: .userInteractive)
    private let onFrame: (CVPixelBuffer, CMTime) -> Void
    private let onError: (String) -> Void
    public private(set) var width = 0, height = 0
    public private(set) var displayID: CGDirectDisplayID = 0
    /// Called instead of `onError` when the user ends the capture from macOS itself (the screen-sharing
    /// indicator's Stop Sharing in the menu bar or Control Center).
    public var onUserStopped: (() -> Void)?

    public init(onFrame: @escaping (CVPixelBuffer, CMTime) -> Void, onError: @escaping (String) -> Void) {
        self.onFrame = onFrame; self.onError = onError
    }

    /// Picks the main display. `nativePixels` captures at the panel's pixel size (Retina),
    /// otherwise at its point size. Sizes are capped to `maxWidth` and forced even.
    public func start(fps: Int32, displayID: CGDirectDisplayID? = nil, nativePixels: Bool = true, showsCursor: Bool = true, maxWidth: Int? = nil) async throws {
        let content = try await SCShareableContent.excludingDesktopWindows(false, onScreenWindowsOnly: true)
        let wanted = displayID ?? CGMainDisplayID()
        guard let display = content.displays.first(where: { $0.displayID == wanted }) ?? content.displays.first else {
            throw NSError(domain: "Capture", code: 1, userInfo: [NSLocalizedDescriptionKey: "no display"])
        }
        var w = display.width, h = display.height
        if nativePixels, let mode = CGDisplayCopyDisplayMode(display.displayID) {
            w = mode.pixelWidth; h = mode.pixelHeight
        }
        if let maxWidth, w > maxWidth { h = h * maxWidth / w; w = maxWidth }
        width = w & ~1; height = h & ~1
        self.displayID = display.displayID

        let filter = SCContentFilter(display: display, excludingWindows: [])
        let config = SCStreamConfiguration()
        config.width = width
        config.height = height
        config.minimumFrameInterval = CMTime(value: 1, timescale: fps)
        config.queueDepth = 3
        // Until the client draws its own cursor overlay (M7), include the cursor in the video.
        config.showsCursor = showsCursor
        // Full-range 4:2:0 with explicit sRGB / BT.709 colour, so the iMac doesn't have to guess
        // (a range or matrix mismatch shows up as washed-out contrast).
        config.pixelFormat = kCVPixelFormatType_420YpCbCr8BiPlanarFullRange
        config.colorSpaceName = CGColorSpace.sRGB
        config.colorMatrix = CGDisplayStream.yCbCrMatrix_ITU_R_709_2

        let s = SCStream(filter: filter, configuration: config, delegate: self)
        try s.addStreamOutput(self, type: .screen, sampleHandlerQueue: queue)
        try await s.startCapture()
        stream = s
    }

    public func stop() async {
        guard let s = stream else { return }
        stream = nil
        try? await s.stopCapture()
    }

    public func stream(_ stream: SCStream, didOutputSampleBuffer sample: CMSampleBuffer, of type: SCStreamOutputType) {
        guard type == .screen, sample.isValid,
              let attachments = CMSampleBufferGetSampleAttachmentsArray(sample, createIfNecessary: false) as? [[SCStreamFrameInfo: Any]],
              let raw = attachments.first?[.status] as? Int,
              SCFrameStatus(rawValue: raw) == .complete,   // idle/blank frames carry no new image
              let pb = CMSampleBufferGetImageBuffer(sample) else { return }
        onFrame(pb, CMSampleBufferGetPresentationTimeStamp(sample))
    }

    public func stream(_ stream: SCStream, didStopWithError error: Error) {
        let e = error as NSError
        if e.domain == SCStreamErrorDomain, e.code == SCStreamError.Code.userStopped.rawValue, let stopped = onUserStopped {
            stopped(); return
        }
        onError("capture stopped: \(error.localizedDescription)")
    }
}
