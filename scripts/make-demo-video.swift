// joins clips of screen recordings into one small MP4 for the README (no ffmpeg needed)
// usage: swift scripts/make-demo-video.swift <out.mp4> <video>:<start>-<end> [<video>:<start>-<end> ...]
//   e.g. swift scripts/make-demo-video.swift img/demo.mp4 scene1.mov:0-27 scene2.mov:6-57
// sound is dropped; the result is 1280 wide, H.264 at DEMO_BITRATE bits a second (default 1,200,000)
import AVFoundation

let args = CommandLine.arguments
guard args.count >= 3 else { print("usage: swift scripts/make-demo-video.swift <out.mp4> <video>:<start>-<end> ..."); exit(2) }
let out = URL(fileURLWithPath: args[1])
let composition = AVMutableComposition()
guard let track = composition.addMutableTrack(withMediaType: .video, preferredTrackID: kCMPersistentTrackID_Invalid) else { exit(1) }
var cursor = CMTime.zero
let sem = DispatchSemaphore(value: 0)
var failed: String?
Task {
    for clip in args.dropFirst(2) {
        guard let colon = clip.lastIndex(of: ":") else { failed = "bad clip \(clip)"; break }
        let path = String(clip[..<colon])
        let range = clip[clip.index(after: colon)...].split(separator: "-").compactMap { Double($0) }
        guard range.count == 2, range[1] > range[0] else { failed = "bad range in \(clip)"; break }
        let asset = AVURLAsset(url: URL(fileURLWithPath: path))
        guard let source = try? await asset.loadTracks(withMediaType: .video).first else { failed = "no video in \(path)"; break }
        let start = CMTime(seconds: range[0], preferredTimescale: 600), length = CMTime(seconds: range[1] - range[0], preferredTimescale: 600)
        do { try track.insertTimeRange(CMTimeRange(start: start, duration: length), of: source, at: cursor) } catch { failed = "\(error)"; break }
        if cursor == .zero { track.preferredTransform = (try? await source.load(.preferredTransform)) ?? .identity }
        cursor = cursor + length
        print("added \(path) \(range[0])-\(range[1]) s")
    }
    sem.signal()
}
sem.wait()
if let failed { print(failed); exit(1) }
try? FileManager.default.removeItem(at: out)
// re-encode with a fixed low bitrate: screen recordings are mostly still, and the preset export came out at about
// 0.6 MB a second, too big for the repo. 1280 wide, aspect kept, H.264
let bitrate = Int(ProcessInfo.processInfo.environment["DEMO_BITRATE"] ?? "") ?? 1_200_000
let natural = track.naturalSize
let width = 1280, height = Int((Double(width) * natural.height / natural.width / 2).rounded()) * 2
do {
    let reader = try AVAssetReader(asset: composition)
    let output = AVAssetReaderTrackOutput(track: track, outputSettings: [kCVPixelBufferPixelFormatTypeKey as String: kCVPixelFormatType_32BGRA])
    reader.add(output)
    let writer = try AVAssetWriter(outputURL: out, fileType: .mp4)
    writer.shouldOptimizeForNetworkUse = true
    let input = AVAssetWriterInput(mediaType: .video, outputSettings: [
        AVVideoCodecKey: AVVideoCodecType.h264, AVVideoWidthKey: width, AVVideoHeightKey: height,
        AVVideoScalingModeKey: AVVideoScalingModeResizeAspect,
        AVVideoCompressionPropertiesKey: [AVVideoAverageBitRateKey: bitrate, AVVideoMaxKeyFrameIntervalKey: 120,
                                          AVVideoProfileLevelKey: AVVideoProfileLevelH264HighAutoLevel],
    ])
    input.expectsMediaDataInRealTime = false
    writer.add(input)
    reader.startReading()
    writer.startWriting()
    writer.startSession(atSourceTime: .zero)
    while let sample = output.copyNextSampleBuffer() {
        while !input.isReadyForMoreMediaData { Thread.sleep(forTimeInterval: 0.005) }
        input.append(sample)
    }
    input.markAsFinished()
    let done = DispatchSemaphore(value: 0)
    writer.finishWriting { done.signal() }
    done.wait()
    guard writer.status == .completed else { print("writing failed: \(writer.error.map { "\($0)" } ?? "unknown")"); exit(1) }
} catch {
    print("could not encode: \(error)")
    exit(1)
}
let size = (try? FileManager.default.attributesOfItem(atPath: out.path)[.size] as? Int) ?? 0
print(String(format: "wrote %@: %.1f s, %dx%d, %.1f MB", out.path, cursor.seconds, width, height, Double(size) / 1_000_000))
