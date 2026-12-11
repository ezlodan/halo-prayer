import AppKit
import Accelerate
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

/// The lens. For the thin band of pixels along the notch's outline, a table built once per
/// size says which input pixel each colour channel reads; everything else is copied straight
/// through, row by row. Per frame that's a memcpy plus a small gather, cheap on the CPU.
///
/// The bend is monotone on purpose: the sample point never moves inward faster than the pixel
/// itself (max slope 2·strength/band < 1), so the edge compresses smoothly instead of folding
/// into mirrored, rainbow bands.
final class RefractionProcessor: @unchecked Sendable {
    private let lock = NSLock()
    private var width = 0, height = 0
    /// Destination pixel indices in the band, and the source pixel each channel reads.
    private var bandDst: [Int32] = [], srcR: [Int32] = [], srcG: [Int32] = [], srcB: [Int32] = []
    /// The same sources as byte offsets for the current row stride (rebuilt if it changes).
    private var offR: [Int] = [], offG: [Int] = [], offB: [Int] = []
    private var offRowBytes = -1
    private var out: [UInt8] = []
    private var blurred: [UInt8] = []
    /// Per row: how frosted it is (1 = fully frosted, 0 = clear). Solid sky sits on top of the
    /// frosted rows; the bottom quarter is clear.
    private var frost: [Float] = []

    /// Where the frost is full, where it has cleared (fractions of the open notch's height),
    /// and how soft it is (blur radius in points).
    static let frostFullUntil: CGFloat = 0.6
    static let clearFrom: CGFloat = 0.76
    static let frostRadius: CGFloat = 10
    /// Above this the sky is fully opaque, so nothing needs blurring there.
    static let hiddenUntil: CGFloat = 0.4
    private var kernel = 1

    /// Width of the bending band along the edge, and how far (in points) the rim reaches in.
    static let band: CGFloat = 16
    static let strength: CGFloat = 4
    /// Red bends a touch more than green, blue a touch less: a faint fringe, not a rainbow.
    static let fringe: Double = 0.01

    func configure(width w: Int, height h: Int, scale: CGFloat, flare: CGFloat, bottomRadius: CGFloat) {
        lock.lock(); defer { lock.unlock() }
        guard w != width || h != height || bandDst.isEmpty else { return }
        width = w; height = h
        out = .init(repeating: 255, count: w * h * 4)
        blurred = out
        frost = (0..<h).map { y in
            let f = (CGFloat(y) + 0.5) / CGFloat(h)
            if f < Self.hiddenUntil { return 0 }   // under the solid sky: never seen, skip the work
            if f <= Self.frostFullUntil { return 1 }
            if f >= Self.clearFrom { return 0 }
            let t = Float((f - Self.frostFullUntil) / (Self.clearFrom - Self.frostFullUntil))
            return 1 - t * t * (3 - 2 * t)   // smoothstep: no visible seam
        }
        kernel = Int(Self.frostRadius * scale) * 2 + 1
        bandDst = []; srcR = []; srcG = []; srcB = []; offRowBytes = -1

        let s = Double(scale)
        // The notch body: inside the top flares, rounded bottom corners. Its top meets the
        // screen edge, so only the sides and bottom bend light.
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
                guard d > 0, d < band else { continue }
                // Quadratic falloff: strongest at the rim, zero (and flat) at the band's inner edge.
                let t = 1 - d / band
                let amount = strength * t * t
                func sample(_ k: Double) -> Int32 {
                    let sx = min(Double(w - 1), max(0, px - nx * amount * k))
                    let sy = min(Double(h - 1), max(0, py - ny * amount * k))
                    return Int32(Int(sy) * w + Int(sx))
                }
                bandDst.append(Int32(y * w + x))
                srcR.append(sample(1 + Self.fringe)); srcG.append(sample(1)); srcB.append(sample(1 - Self.fringe))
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
        let w = width
        if rowBytes != offRowBytes {
            func byteOffsets(_ idx: [Int32]) -> [Int] { idx.map { (Int($0) / w) * rowBytes + (Int($0) % w) * 4 } }
            offR = byteOffsets(srcR); offG = byteOffsets(srcG); offB = byteOffsets(srcB)
            offRowBytes = rowBytes
        }
        let src = base.assumingMemoryBound(to: UInt8.self)
        out.withUnsafeMutableBufferPointer { o in
            guard let dst = o.baseAddress else { return }
            // Straight copy of every row (BGRA in, BGRA out)...
            for y in 0..<height {
                memcpy(dst + y * w * 4, src + y * rowBytes, w * 4)
            }
            // ...then the bent rim on top.
            bandDst.withUnsafeBufferPointer { bd in
            offR.withUnsafeBufferPointer { r in
            offG.withUnsafeBufferPointer { g in
            offB.withUnsafeBufferPointer { b in
                for k in 0..<bd.count {
                    let d = Int(bd[k]) * 4
                    dst[d] = src[b[k]]
                    dst[d + 1] = src[g[k] + 1]
                    dst[d + 2] = src[r[k] + 2]
                    dst[d + 3] = 255
                }
            }}}}
            // Frost: blur the whole frame once, then mix it in row by row.
            blurred.withUnsafeMutableBufferPointer { b in
                guard let bp = b.baseAddress else { return }
                // Only the rows that show frost (plus a kernel's worth of margin) get blurred.
                guard let first = frost.firstIndex(where: { $0 > 0 }),
                      let last = frost.lastIndex(where: { $0 > 0 }) else { return }
                let y0 = max(0, first - kernel / 2), y1 = min(height, last + 1 + kernel / 2)
                var srcBuf = vImage_Buffer(data: dst + y0 * w * 4, height: vImagePixelCount(y1 - y0),
                                           width: vImagePixelCount(w), rowBytes: w * 4)
                var dstBuf = vImage_Buffer(data: bp + y0 * w * 4, height: vImagePixelCount(y1 - y0),
                                           width: vImagePixelCount(w), rowBytes: w * 4)
                let k = UInt32(kernel)
                _ = vImageTentConvolve_ARGB8888(&srcBuf, &dstBuf, nil, 0, 0, k, k, nil, vImage_Flags(kvImageEdgeExtend))
                for y in 0..<height {
                    let f = frost[y]
                    guard f > 0 else { continue }
                    let row = y * w * 4
                    if f >= 1 {
                        memcpy(dst + row, bp + row, w * 4)
                    } else {
                        let a = UInt16(f * 256), ia = 256 - a
                        for i in row..<(row + w * 4) {
                            dst[i] = UInt8((UInt16(bp[i]) * a + UInt16(dst[i]) * ia) >> 8)
                        }
                    }
                }
            }
        }
        let data = Data(out) as CFData
        guard let provider = CGDataProvider(data: data) else { return nil }
        return CGImage(width: width, height: height, bitsPerComponent: 8, bitsPerPixel: 32,
                       bytesPerRow: width * 4, space: CGColorSpace(name: CGColorSpace.sRGB)!,
                       bitmapInfo: CGBitmapInfo(rawValue: CGImageAlphaInfo.noneSkipFirst.rawValue
                                                | CGBitmapInfo.byteOrder32Little.rawValue),
                       provider: provider, decode: nil, shouldInterpolate: true, intent: .defaultIntent)
    }
}
