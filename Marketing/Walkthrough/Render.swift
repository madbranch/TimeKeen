import AVFoundation
import AppKit
import CoreImage

// Record.swift measures each highlight in screen points, and emits its position
// both in the raw capture and on the fixed 55-second review timeline.
struct Cue: Decodable {
    let from, to, source: Double
    let x, y, width, height, radius: Double
    let tap: Bool
    var caption: String?
    var anchor: Double { tap ? to : (from + to) / 2 }
}

final class Footage {
    let cues: [Cue]
    let screenScale: Double

    let reader: AVAssetReader
    typealias Sample = CMReadySampleBuffer<CMSampleBuffer.DynamicContent>
    let provider: AVAssetReaderOutput.Provider<Sample>
    var next: Sample?
    var frame: CGImage?
    let ci = CIContext(options: [.cacheIntermediates: false])

    init(_ name: String, screenScale: Double, tapCaptions: [String]) async throws {
        self.screenScale = screenScale
        let file = name + ".mov"
        let data = try Data(contentsOf: URL(fileURLWithPath: name + ".json"))
        var markers = try JSONDecoder().decode([Cue].self, from: data)
        // Only the opening taps need context. Let the UI explain the remaining steps.
        var captions = tapCaptions.makeIterator()
        for index in markers.indices where markers[index].tap {
            markers[index].caption = captions.next()
        }
        cues = markers
        precondition(
            !cues.isEmpty
                && zip(cues, cues.dropFirst()).allSatisfy {
                    $0.to <= $1.from && $0.source < $1.source
                }, "Missing or out-of-order cues in " + name)

        let asset = AVURLAsset(url: URL(fileURLWithPath: file))
        guard let track = try await asset.loadTracks(withMediaType: .video).first else {
            throw CocoaError(.fileReadCorruptFile)
        }
        reader = try AVAssetReader(asset: asset)
        let output = AVAssetReaderTrackOutput(
            track: track,
            outputSettings: [kCVPixelBufferPixelFormatTypeKey as String: Int(kCVPixelFormatType_32BGRA)])
        provider = reader.outputProvider(for: output)
        try reader.start()
        next = try await provider.next()
    }

    // Interpolate between measured events. Test runner startup, device speed
    // and sync latency can change between takes without moving the chapter cut.
    func sourceTime(_ time: Double) -> Double {
        let first = cues.first!
        if time <= first.anchor { return first.source + time - first.anchor }
        for (a, b) in zip(cues, cues.dropFirst()) where time <= b.anchor {
            // The Watch waits two seconds with the picker open and again after
            // sync. Keep the highlight within that settled part of the footage.
            if self === watch && a.tap {
                let settled = b.source - min(1.2, b.anchor - b.from)
                if time < b.from {
                    return a.source + (settled - a.source) * (time - a.anchor) / (b.from - a.anchor)
                }
                return settled + (b.source - settled) * (time - b.from) / (b.anchor - b.from)
            }
            return a.source + (b.source - a.source) * (time - a.anchor) / (b.anchor - a.anchor)
        }
        let last = cues.last!
        return last.source + time - last.anchor
    }

    func at(_ time: Double) async throws -> CGImage {
        let t = sourceTime(time)

        while let sample = next, sample.presentationTimeStamp.seconds <= t {
            sample.withUnsafeSampleBuffer { buffer in
                if let pixels = buffer.imageBuffer {
                    let image = CIImage(cvPixelBuffer: pixels)
                    frame = ci.createCGImage(image, from: image.extent)!
                }
            }
            next = try await provider.next()
        }
        guard let frame else { throw CocoaError(.fileReadCorruptFile) }
        return frame
    }
}

let watch = try await Footage("Start", screenScale: 2, tapCaptions: ["Start on Apple Watch"])
let phone = try await Footage("Finish", screenScale: 3, tapCaptions: ["Finish on iPhone"])
let solo = try await Footage("Solo", screenScale: 3, tapCaptions: ["Use iPhone alone", "Confirm the earlier start"])

// Older captures used the live system clock and have no override.
let timeFile = URL(fileURLWithPath: "Time.json")
let watchTime = FileManager.default.fileExists(atPath: timeFile.path)
    ? try JSONDecoder().decode(String.self, from: Data(contentsOf: timeFile)) : nil

let W = 1080
let H = 1920
let fps = 24
func color(_ n: Int) -> NSColor {
    NSColor(
        srgbRed: Double(n >> 16) / 255, green: Double((n >> 8) & 255) / 255, blue: Double(n & 255) / 255,
        alpha: 1)
}
let white = NSColor.white
let url = URL(fileURLWithPath: CommandLine.arguments[1])
let writer = try AVAssetWriter(url: url, fileType: .mp4)
writer.shouldOptimizeForNetworkUse = true
let input = AVAssetWriterInput(
    mediaType: .video,
    outputSettings: [
        AVVideoCodecKey: AVVideoCodecType.h264, AVVideoWidthKey: W, AVVideoHeightKey: H,
        AVVideoCompressionPropertiesKey: [
            AVVideoAverageBitRateKey: 2_500_000, AVVideoMaxKeyFrameIntervalKey: 48,
            AVVideoProfileLevelKey: AVVideoProfileLevelH264HighAutoLevel,
        ],
        AVVideoColorPropertiesKey: [
            AVVideoColorPrimariesKey: AVVideoColorPrimaries_ITU_R_709_2,
            AVVideoTransferFunctionKey: AVVideoTransferFunction_ITU_R_709_2,
            AVVideoYCbCrMatrixKey: AVVideoYCbCrMatrix_ITU_R_709_2,
        ],
    ])
let attributes = CVPixelBufferCreationAttributes(
    pixelFormatType: .init(rawValue: kCVPixelFormatType_32BGRA), size: .init(width: W, height: H))
let receiver = writer.inputPixelBufferReceiver(for: input, pixelBufferAttributes: attributes)
try writer.start()
writer.startSession(atSourceTime: .zero)
let handoff = watch.cues.last!.to
let phoneOnly = 26
let duration = 55
let space = CGColorSpace(name: CGColorSpace.sRGB)!
func render(_ buf: CVPixelBuffer, _ screen: CGImage, _ time: Double, _ clip: Footage) {
    let onWatch = clip === watch
    let width = Double(screen.width) / clip.screenScale
    let height = Double(screen.height) / clip.screenScale
    let scale = min(832 / width, 1748 / height)
    let bounds = CGRect(
        x: (Double(W) - width * scale) / 2, y: (Double(H) - height * scale) / 2, width: width * scale,
        height: height * scale)
    let corner: Double = onWatch ? 175 : 112
    let shape = CGPath(roundedRect: bounds, cornerWidth: corner, cornerHeight: corner, transform: nil)
    CVPixelBufferLockBaseAddress(buf, [])
    let ctx = CGContext(
        data: CVPixelBufferGetBaseAddress(buf), width: W, height: H, bitsPerComponent: 8,
        bytesPerRow: CVPixelBufferGetBytesPerRow(buf), space: space,
        bitmapInfo: CGImageAlphaInfo.premultipliedFirst.rawValue | CGBitmapInfo.byteOrder32Little.rawValue)!
    ctx.interpolationQuality = .high
    NSGraphicsContext.current = NSGraphicsContext(cgContext: ctx, flipped: false)
    let gradient = CGGradient(
        colorsSpace: space, colors: [color(0x103748).cgColor, color(0x071421).cgColor] as CFArray,
        locations: [0, 1])!
    ctx.drawLinearGradient(
        gradient, start: CGPoint(x: 0, y: H), end: CGPoint(x: 680, y: 0),
        options: [.drawsBeforeStartLocation, .drawsAfterEndLocation])
    ctx.saveGState()
    ctx.setShadow(
        offset: CGSize(width: 0, height: -8), blur: 30, color: NSColor.black.withAlphaComponent(0.4).cgColor)
    ctx.setFillColor(NSColor.black.cgColor)
    ctx.addPath(shape)
    ctx.fillPath()
    ctx.restoreGState()
    ctx.saveGState()
    ctx.addPath(shape)
    ctx.clip()
    ctx.draw(screen, in: bounds)
    // simctl status_bar only works on the phone. Cover the Watch system time
    // within its 38-point status bar, leaving the recorded app content intact.
    if onWatch, let watchTime {
        ctx.setFillColor(NSColor.black.cgColor)
        ctx.fill(CGRect(x: bounds.midX, y: bounds.maxY - 38 * scale, width: bounds.width / 2, height: 38 * scale))
        let clock = NSAttributedString(string: watchTime, attributes: [
            .font: NSFont.monospacedDigitSystemFont(ofSize: 15.5 * scale, weight: .medium),
            .foregroundColor: white,
        ])
        clock.draw(at: CGPoint(x: bounds.maxX - 16 * scale - clock.size().width,
                               y: bounds.maxY - 26 * scale - clock.size().height / 2))
    }
    ctx.restoreGState()
    ctx.setStrokeColor(NSColor.white.withAlphaComponent(0.18).cgColor)
    ctx.setLineWidth(2)
    ctx.addPath(shape)
    ctx.strokePath()

    func smooth(_ t: Double) -> Double {
        let k = max(0, min(1, t))
        return k * k * (3 - 2 * k)
    }
    let shade = color(0x03162a)
    let edge = color(0xffce64)
    if let cue = clip.cues.first(where: { $0.from <= time && time < $0.to }) {
        let fadeIn = cue.caption == nil ? 0.30 : 0.18
        let intensity = smooth((time - cue.from) / fadeIn) * smooth((cue.to - time) / (cue.tap ? 0.19 : 0.3))
        let down = cue.tap ? smooth((time - cue.to + 0.38) / 0.23) : 0
        let inset = down * 5
        var rect = CGRect(
            x: bounds.minX + cue.x * scale, y: bounds.maxY - (cue.y + cue.height) * scale,
            width: cue.width * scale, height: cue.height * scale
        )
        // Keep the glow around short text buttons clear of the adjacent labels.
        if cue.tap && !onWatch && cue.width < width * 0.6 {
            rect = rect.insetBy(dx: -6 * scale, dy: max(0, (cue.height - 40) * scale / 2))
        }
        rect = rect.insetBy(dx: inset, dy: inset)
        let radius = min(cue.radius * scale - inset, rect.height / 2)
        let path = CGPath(roundedRect: rect, cornerWidth: radius, cornerHeight: radius, transform: nil)
        let base = onWatch ? 0.0 : 0.10
        let dim = onWatch ? 0.25 : 0.17
        ctx.setFillColor(shade.withAlphaComponent(base + (dim - base) * intensity).cgColor)
        ctx.addPath(shape)
        ctx.addPath(path)
        ctx.fillPath(using: .evenOdd)
        ctx.setFillColor(shade.withAlphaComponent(base * (1 - intensity)).cgColor)
        ctx.addPath(path)
        ctx.fillPath()
        ctx.setAlpha(intensity)
        ctx.beginTransparencyLayer(auxiliaryInfo: nil)
        ctx.saveGState()
        ctx.addPath(shape)
        ctx.clip()
        let glow = color(0xffba43)
        ctx.setShadow(offset: .zero, blur: 26, color: glow.cgColor)
        ctx.setLineWidth(9)
        ctx.setStrokeColor(color(0xc07400).withAlphaComponent(0.6).cgColor)
        ctx.addPath(path)
        ctx.strokePath()
        ctx.setShadow(offset: .zero, blur: 11, color: glow.cgColor)
        ctx.setLineWidth(5 + down * 2)
        ctx.setStrokeColor(edge.cgColor)
        ctx.addPath(path)
        ctx.strokePath()
        ctx.restoreGState()
        if let caption = cue.caption {
            // Attach the caption to the glow, even at the bottom edge of the Watch.
            let label = NSAttributedString(string: caption, attributes: [
                .font: NSFont.systemFont(ofSize: 46, weight: .semibold), .foregroundColor: shade,
            ])
            let size = label.size()
            let tab = CGRect(x: rect.midX - size.width / 2 - 24, y: rect.minY - size.height - 14,
                             width: size.width + 48, height: size.height + 16)
            ctx.setFillColor(edge.cgColor)
            ctx.addPath(CGPath(roundedRect: tab, cornerWidth: 18, cornerHeight: 18, transform: nil))
            ctx.fillPath()
            label.draw(at: CGPoint(x: tab.midX - size.width / 2, y: tab.midY - size.height / 2))
        }
        ctx.endTransparencyLayer()
    } else if !onWatch {
        ctx.setFillColor(shade.withAlphaComponent(0.10).cgColor)
        ctx.addPath(shape)
        ctx.fillPath()
    }
    NSGraphicsContext.current = nil
    CVPixelBufferUnlockBaseAddress(buf, [])
}
for i in 0..<duration * fps {
    let time = Double(i) / Double(fps)
    let clip = time < handoff ? watch : (time < Double(phoneOnly) ? phone : solo)
    let frame = try await clip.at(time)
    let pixelBuffer = try receiver.pixelBufferPool!.makeMutablePixelBuffer()
    autoreleasepool { pixelBuffer.withUnsafeBuffer { render($0, frame, time, clip) } }
    try await receiver.append(
        CVReadOnlyPixelBuffer(pixelBuffer), with: CMTime(value: Int64(i), timescale: Int32(fps)))
}
receiver.finish()
await writer.finishWriting()
guard writer.status == .completed else { throw writer.error! }
