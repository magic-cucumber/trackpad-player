import AVFoundation
import Foundation
import UniformTypeIdentifiers

nonisolated struct ImportRequest: Hashable, Sendable {
    static let allowedContentTypes: [UTType] = [.audio, .movie, .video]

    let id = UUID()
    let url: URL
    let isVideo: Bool

    init?(url: URL) {
        guard url.isFileURL else { return nil }
        let type =
            (try? url.resourceValues(forKeys: [.contentTypeKey]))?.contentType
            ?? UTType(filenameExtension: url.pathExtension)
        guard let type, Self.allowedContentTypes.contains(where: { type.conforms(to: $0) }) else {
            return nil
        }
        self.url = url
        isVideo = type.conforms(to: .movie) || type.conforms(to: .video)
    }
}

nonisolated struct PreparedMedia: Hashable, Sendable {
    let sourceURL: URL
    let haptics: HapticTrack
    let videoDuration: TimeInterval?

    var duration: TimeInterval { videoDuration ?? haptics.duration }
}

nonisolated protocol AudioAnalyzer: Sendable {
    func analyze(_ samples: [Float], progress: @escaping AudioPreparation.Progress) async throws
        -> [HapticFrame]
}

actor AudioPreparation {
    static let shared = AudioPreparation()

    private var analyzer: any AudioAnalyzer = ClassicAudioAnalyzer()

    private init() {}

    enum Stage: Sendable {
        case separating
        case decoding
        case analyzing
    }

    typealias Progress = @MainActor @Sendable (Stage, Double) -> Void

    func setAnalyzer(_ audioAnalyzer: any AudioAnalyzer) {
        analyzer = audioAnalyzer
    }

    func prepare(_ request: ImportRequest, progress: @escaping Progress) async throws
        -> PreparedMedia
    {
        let analyzer = self.analyzer
        let samples: [Float]
        let videoDuration: TimeInterval?
        if request.isVideo {
            await progress(.separating, 0)
            let asset = AVURLAsset(
                url: request.url, options: [AVURLAssetPreferPreciseDurationAndTimingKey: true])
            let hasVideo = try await !asset.loadTracks(withMediaType: .video).isEmpty
            let duration = try await asset.load(.duration).seconds
            guard duration.isFinite, duration > 0 else { throw PreparationError.invalidVideo }
            if hasVideo {
                guard try await asset.load(.isPlayable) else { throw PreparationError.invalidVideo }
            }
            videoDuration = hasVideo ? duration : nil
            if let audioTrack = try await asset.loadTracks(withMediaType: .audio).first {
                samples = try await VideoAudioDecoder.decodeMono(
                    asset, track: audioTrack, duration: duration, progress: progress)
            } else {
                samples = []
            }
        } else {
            videoDuration = nil
            samples = try await AudioPCMDecoder.decodeMono(
                request.url, sampleRate: HapticTrack.sampleRate, progress: progress)
        }

        guard !samples.isEmpty || videoDuration != nil else { throw PreparationError.emptyAudio }
        let frames = samples.isEmpty ? [] : try await analyzer.analyze(samples, progress: progress)
        try Task.checkCancellation()
        guard !frames.isEmpty || videoDuration != nil else { throw PreparationError.emptyAudio }
        return PreparedMedia(
            sourceURL: request.url, haptics: HapticTrack(frames: frames),
            videoDuration: videoDuration)
    }
}

private enum PreparationError: LocalizedError {
    case emptyAudio
    case invalidVideo

    var errorDescription: String? {
        switch self {
        case .emptyAudio: "文件中没有可播放的音频。"
        case .invalidVideo: "无法播放此视频。"
        }
    }
}
