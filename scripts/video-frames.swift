// contact sheets from a screen recording, for checking a demo video frame by frame (no ffmpeg needed)
// usage: swift scripts/video-frames.swift <video.mov> <out-prefix> [seconds between frames, default 2] [frames per sheet, default 6]
// writes <out-prefix>-1.png, -2.png ...: frames in a 2-column grid, each stamped with its time
import AppKit
import AVFoundation

let args = CommandLine.arguments
guard args.count >= 3 else { print("usage: swift scripts/video-frames.swift <video> <out-prefix> [step] [per sheet]"); exit(2) }
let asset = AVURLAsset(url: URL(fileURLWithPath: args[1]))
let step = args.count > 3 ? Double(args[3]) ?? 2 : 2
let perSheet = args.count > 4 ? Int(args[4]) ?? 6 : 6
let sem = DispatchSemaphore(value: 0)
var duration = 0.0, size = CGSize.zero
Task {
    duration = (try? await asset.load(.duration))?.seconds ?? 0
    if let track = try? await asset.loadTracks(withMediaType: .video).first { size = (try? await track.load(.naturalSize)) ?? .zero }
    sem.signal()
}
sem.wait()
print(String(format: "duration %.1f s, %dx%d", duration, Int(size.width), Int(size.height)))
let gen = AVAssetImageGenerator(asset: asset)
gen.appliesPreferredTrackTransform = true
gen.maximumSize = CGSize(width: 900, height: 900)
gen.requestedTimeToleranceBefore = .zero
gen.requestedTimeToleranceAfter = CMTime(seconds: 0.2, preferredTimescale: 600)
var frames: [(Double, CGImage)] = []
var t = 0.0
while t < duration {
    if let img = try? gen.copyCGImage(at: CMTime(seconds: t, preferredTimescale: 600), actualTime: nil) { frames.append((t, img)) }
    t += step
}
for (n, chunk) in stride(from: 0, to: frames.count, by: perSheet).map({ Array(frames[$0..<min($0 + perSheet, frames.count)]) }).enumerated() {
    let w = chunk[0].1.width, h = chunk[0].1.height, cols = 2, rows = (chunk.count + 1) / 2
    let rep = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: w * cols, pixelsHigh: h * rows, bitsPerSample: 8, samplesPerPixel: 4,
                               hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0)!
    NSGraphicsContext.saveGraphicsState()
    NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: rep)
    for (i, (time, img)) in chunk.enumerated() {
        let rect = CGRect(x: (i % cols) * w, y: (rows - 1 - i / cols) * h, width: w, height: h)
        NSGraphicsContext.current!.cgContext.draw(img, in: rect)
        let label = String(format: " %.0f s ", time) as NSString
        label.draw(at: CGPoint(x: rect.minX + 8, y: rect.maxY - 34), withAttributes: [
            .font: NSFont.boldSystemFont(ofSize: 22), .foregroundColor: NSColor.yellow, .backgroundColor: NSColor.black,
        ])
    }
    NSGraphicsContext.restoreGraphicsState()
    let out = "\(args[2])-\(n + 1).png"
    try! rep.representation(using: .png, properties: [:])!.write(to: URL(fileURLWithPath: out))
    print("wrote \(out)")
}
