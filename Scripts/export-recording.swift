// Offline conversion of the hosted simulator's synthetic capture.
// Run with xcrun swift. Never substitute screenshots for a failed recording.
import AVFoundation
import Foundation

enum CaptureError: Error {
    case noVideo, overLimit
}

let source = AVURLAsset(url: URL(fileURLWithPath: CommandLine.arguments[1]))
let target = URL(fileURLWithPath: CommandLine.arguments[2])
let limit = Int(CommandLine.arguments[3]) ?? 0
let original = try await source.load(.duration).seconds
guard original.isFinite, original > 1, limit > 0 else { throw CaptureError.noVideo }

let presets = [AVAssetExportPreset1920x1080, AVAssetExportPreset1280x720, AVAssetExportPreset960x540]
var exported = false
for preset in presets {
    guard let encoder = AVAssetExportSession(asset: source, presetName: preset),
          encoder.supportedFileTypes.contains(.mp4) else { continue }
    encoder.shouldOptimizeForNetworkUse = true
    do {
        if #available(macOS 15.0, *) {
            try await encoder.export(to: target, as: .mp4)
        } else {
            encoder.outputURL = target
            encoder.outputFileType = .mp4
            await encoder.export()
            guard encoder.status == .completed else { throw CaptureError.noVideo }
        }
        let duration = try await AVURLAsset(url: target).load(.duration).seconds
        let size = try target.resourceValues(forKeys: [.fileSizeKey]).fileSize ?? 0
        if size > 0, size <= limit, abs(duration - original) < 0.15 {
            print("Recording: \(preset), \(size) bytes, \(duration) seconds")
            exported = true
            break
        }
    } catch {
        print("Recording conversion failed for \(preset)")
    }
    if FileManager.default.fileExists(atPath: target.path) {
        try FileManager.default.removeItem(at: target)
    }
}
guard exported else { throw CaptureError.overLimit }
