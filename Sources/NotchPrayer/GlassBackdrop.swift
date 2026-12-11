import AppKit
import Combine
import CoreMedia
import CoreVideo
import ScreenCaptureKit

/// Custom refracting glass for the bottom of the open notch.
///
/// Apple's Liquid Glass on macOS 27 frosts a large pane so heavily that nothing behind it is
/// readable (checked with a bare test app, every variant). So the notch makes its own:
///
/// 1. While the notch is open, ScreenCaptureKit streams the strip of screen underneath it
///    (our own windows excluded), at 30 fps.
/// 2. Each frame is bent like the edge of a thick lens: near the notch's outline, pixels are
///    sampled from further inside, more strongly the closer they are to the edge, with red and
///    blue bent slightly differently for a hint of colour fringing. The middle stays crisp.
/// 3. SwiftUI draws the result under the scene, then adds the time-of-day tint and a specular
///    rim on top.
///
/// Needs Screen Recording permission for Notch Prayer. Without it, the system glass is used.
@MainActor
final class GlassBackdrop: NSObject, ObservableObject {
    @Published private(set) var image: CGImage?
    @Published private(set) var permitted = CGPreflightScreenCaptureAccess()

    private var stream: SCStream?
    private let processor = RefractionProcessor()
    private let queue = DispatchQueue(label: "notch.glass.capture", qos: .userInteractive)
    private var starting = false
    private var askedForPermission = false

    static var debug: Bool { CommandLine.arguments.contains("--glass-debug") }
    private static func log(_ line: String) { if debug { print(line); fflush(stdout) } }

    /// Starts streaming the screen under `rect` (global AppKit coordinates, points).
    /// `topInset`, `bottomRadius` describe the notch outline inside that rect, for the lens.
    func start(rect: NSRect, screen: NSScreen, flare: CGFloat, bottomRadius: CGFloat) {
        permitted = CGPreflightScreenCaptureAccess()
        guard permitted else {
            if !askedForPermission {
                askedForPermission = true
                // Shows the system prompt once; the user can also enable it in System Settings.
                permitted = CGRequestScreenCaptureAccess()
            }
            Self.log("glass backdrop: no Screen Recording permission")
            return
        }
        guard stream == nil, !starting else { return }
        starting = true
        let scale = screen.backingScaleFactor
        let displayID = (screen.deviceDescription[NSDeviceDescriptionKey("NSScreenNumber")] as? NSNumber)?.uint32Value ?? CGMainDisplayID()
        // ScreenCaptureKit wants the source rect in the display's own top-left point space.
        let source = CGRect(x: rect.minX - screen.frame.minX,
                            y: screen.frame.maxY - rect.maxY,
                            width: rect.width, height: rect.height)
        processor.configure(width: Int(rect.width * scale), height: Int(rect.height * scale),
                            scale: scale, flare: flare, bottomRadius: bottomRadius)

        Task { @MainActor in
            defer { starting = false }
            do {
                let content = try await SCShareableContent.excludingDesktopWindows(false, onScreenWindowsOnly: true)
                guard let display = content.displays.first(where: { $0.displayID == displayID }) ?? content.displays.first else { return }
                let mine = content.applications.filter { $0.processID == ProcessInfo.processInfo.processIdentifier }
                let filter = SCContentFilter(display: display, excludingApplications: mine, exceptingWindows: [])
                let config = SCStreamConfiguration()
                config.sourceRect = source
                config.width = Int(rect.width * scale)
                config.height = Int(rect.height * scale)
                config.pixelFormat = kCVPixelFormatType_32BGRA
                config.showsCursor = false
                config.minimumFrameInterval = CMTime(value: 1, timescale: 30)
                config.queueDepth = 3
                config.colorSpaceName = CGColorSpace.sRGB
                let s = SCStream(filter: filter, configuration: config, delegate: nil)
                let output = FrameSink { [weak self] image in
                    Task { @MainActor in self?.image = image }
                }
                output.processor = processor
                try s.addStreamOutput(output, type: .screen, sampleHandlerQueue: queue)
                try await s.startCapture()
                self.sink = output
                self.stream = s
                Self.log("glass backdrop: streaming \(source) at \(config.width)x\(config.height)")
            } catch {
                Self.log("glass backdrop: failed \(error)")
            }
        }
    }

    private var sink: FrameSink?

    func stop() {
        guard let s = stream else { return }
        stream = nil
        sink = nil
        Task { try? await s.stopCapture() }
    }
}

/// Receives frames on the capture queue, refracts them, hands back a CGImage.
private final class FrameSink: NSObject, SCStreamOutput, @unchecked Sendable {
    var processor: RefractionProcessor?
    let deliver: (CGImage) -> Void

    init(deliver: @escaping (CGImage) -> Void) { self.deliver = deliver }

    func stream(_ stream: SCStream, didOutputSampleBuffer sampleBuffer: CMSampleBuffer, of type: SCStreamOutputType) {
        guard type == .screen, sampleBuffer.isValid,
              let attachments = CMSampleBufferGetSampleAttachmentsArray(sampleBuffer, createIfNecessary: false) as? [[SCStreamFrameInfo: Any]],
              let raw = attachments.first?[.status] as? Int, SCFrameStatus(rawValue: raw) == .complete,
              let pixels = sampleBuffer.imageBuffer,
              let image = processor?.refract(pixels) else { return }
        deliver(image)
    }
}

/// The lens. A lookup table, built once per size, says for every output pixel which input pixel
/// to read for each colour channel; per frame it's a straight gather, cheap on the CPU.
final class RefractionProcessor: @unchecked Sendable {
    private let lock = NSLock()
    private var width = 0, height = 0
    private var mapR: [Int32] = [], mapG: [Int32] = [], mapB: [Int32] = []
    private var out: [UInt8] = []

    /// Width of the bending band along the edge, and how far (in points) the very edge reaches in.
    static let band: CGFloat = 22
    static let strength: CGFloat = 14

    func configure(width w: Int, height h: Int, scale: CGFloat, flare: CGFloat, bottomRadius: CGFloat) {
        lock.lock(); defer { lock.unlock() }
        guard w != width || h != height || mapG.isEmpty else { return }
        width = w; height = h
        let n = w * h
        mapR = .init(repeating: 0, count: n); mapG = mapR; mapB = mapR
        out = .init(repeating: 0, count: n * 4)

        let s = Double(scale)
        // The notch body: inside the top flares, rounded bottom corners. Top edge is open (it
        // meets the screen edge), so only the sides and bottom bend light.
        let left = Double(flare) * s, right = Double(w) - Double(flare) * s
        let bottom = Double(h), r = Double(bottomRadius) * s
        let band = Double(Self.band) * s, strength = Double(Self.strength) * s

        for y in 0..<h {
            for x in 0..<w {
                let px = Double(x) + 0.5, py = Double(y) + 0.5
                // Distance to the outline and the outward normal there.
                var d: Double, nx: Double, ny: Double
                let cy = bottom - r
                if py > cy && (px < left + r || px > right - r) {
                    let cx = px < left + r ? left + r : right - r
                    let vx = px - cx, vy = py - cy
                    let len = max(0.0001, (vx * vx + vy * vy).squareRoot())
                    d = r - len; nx = vx / len; ny = vy / len
                } else {
                    let dl = px - left, dr = right - px, db = bottom - py
                    if db < dl && db < dr { d = db; nx = 0; ny = 1 }
                    else if dl < dr { d = dl; nx = -1; ny = 0 }
                    else { d = dr; nx = 1; ny = 0 }
                }
                let i = y * w + x
                guard d > 0, d < band else {
                    mapR[i] = Int32(i); mapG[i] = Int32(i); mapB[i] = Int32(i)
                    continue
                }
                // Smooth falloff: strongest at the rim, nothing at the inner edge of the band.
                let t = 1 - d / band
                let amount = strength * t * t * t
                func sample(_ k: Double) -> Int32 {
                    let sx = min(Double(w - 1), max(0, px - nx * amount * k))
                    let sy = min(Double(h - 1), max(0, py - ny * amount * k))
                    return Int32(Int(sy) * w + Int(sx))
                }
                mapR[i] = sample(1.08); mapG[i] = sample(1.0); mapB[i] = sample(0.92)
            }
        }
    }

    func refract(_ buffer: CVPixelBuffer) -> CGImage? {
        lock.lock(); defer { lock.unlock() }
        guard width > 0,
              CVPixelBufferGetWidth(buffer) == width, CVPixelBufferGetHeight(buffer) == height else { return nil }
        CVPixelBufferLockBaseAddress(buffer, .readOnly)
        defer { CVPixelBufferUnlockBaseAddress(buffer, .readOnly) }
        guard let base = CVPixelBufferGetBaseAddress(buffer) else { return nil }
        let rowBytes = CVPixelBufferGetBytesPerRow(buffer)
        let src = base.assumingMemoryBound(to: UInt8.self)
        let w = width, n = width * height
        mapR.withUnsafeBufferPointer { mr in
        mapG.withUnsafeBufferPointer { mg in
        mapB.withUnsafeBufferPointer { mb in
        out.withUnsafeMutableBufferPointer { o in
            for i in 0..<n {
                @inline(__always) func at(_ j: Int32) -> Int {
                    let j = Int(j); return (j / w) * rowBytes + (j % w) * 4
                }
                // BGRA in, BGRA out.
                let dst = i * 4
                o[dst] = src[at(mb[i])]
                o[dst + 1] = src[at(mg[i]) + 1]
                o[dst + 2] = src[at(mr[i]) + 2]
                o[dst + 3] = 255
            }
        }}}}
        let data = Data(out) as CFData
        guard let provider = CGDataProvider(data: data) else { return nil }
        return CGImage(width: width, height: height, bitsPerComponent: 8, bitsPerPixel: 32,
                       bytesPerRow: width * 4, space: CGColorSpace(name: CGColorSpace.sRGB)!,
                       bitmapInfo: CGBitmapInfo(rawValue: CGImageAlphaInfo.noneSkipFirst.rawValue
                                                | CGBitmapInfo.byteOrder32Little.rawValue),
                       provider: provider, decode: nil, shouldInterpolate: true, intent: .defaultIntent)
    }
}
