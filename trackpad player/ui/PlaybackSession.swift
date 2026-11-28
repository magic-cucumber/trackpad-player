import AVFoundation
import CoreMedia
import Foundation
import Observation
import os

@MainActor
@Observable
final class PlaybackSession {
    private let engine = PlaybackEngine()
    private let volume = OSAllocatedUnfairLock(initialState: Float(1))
    private let position = OSAllocatedUnfairLock(initialState: PlaybackPosition(startSample: 0))
    @ObservationIgnored private var task: Task<Void, Never>?
    @ObservationIgnored private var operationID = UUID()

    private(set) var videoPlayer: AVPlayer?
    private(set) var elapsed: TimeInterval = 0
    private(set) var seekTarget: TimeInterval?
    private(set) var isPlaying = false
    private(set) var isPausing = false
    private(set) var errorMessage: String?

    func setVolume(_ percent: Double) {
        volume.withLock { $0 = Float(percent / 100) }
    }

    func prepareVideo(for media: PreparedMedia) {
        guard media.videoDuration != nil, videoPlayer == nil else { return }
        let asset = AVURLAsset(
            url: media.sourceURL, options: [AVURLAssetPreferPreciseDurationAndTimingKey: true])
        let player = AVPlayer(playerItem: AVPlayerItem(asset: asset))
        player.isMuted = true
        videoPlayer = player
    }

    func refreshPosition(for media: PreparedMedia) {
        if let videoPlayer {
            let time = videoPlayer.currentTime().seconds
            if time.isFinite { elapsed = min(media.duration, max(0, time)) }
        } else {
            let now = ContinuousClock.now
            let sample = position.withLock { $0.sample(at: now) }
            elapsed = media.haptics.time(atSample: sample)
        }
    }

    func play(_ media: PreparedMedia) {
        guard task == nil else { return }
        start(media, seekTo: elapsed >= media.duration ? 0 : nil, resume: true)
    }

    func seek(to time: TimeInterval, in media: PreparedMedia) {
        guard time.isFinite else { return }
        let target = min(media.duration, max(0, time))
        start(media, seekTo: target, resume: isPlaying && !isPausing && target < media.duration)
    }

    private func start(_ media: PreparedMedia, seekTo target: TimeInterval?, resume: Bool) {
        let previous = task
        interruptPlayback()
        prepareVideo(for: media)
        let id = UUID()
        operationID = id
        errorMessage = nil
        seekTarget = target
        isPlaying = resume
        isPausing = false

        task = Task(priority: .userInitiated) {
            defer {
                if operationID == id {
                    videoPlayer?.pause()
                    if videoPlayer == nil || Task.isCancelled {
                        refreshPosition(for: media)
                    }
                    task = nil
                    seekTarget = nil
                    isPlaying = false
                    isPausing = false
                }
            }
            do {
                // Stop the previous haptic run before changing either playhead.
                await previous?.value
                try Task.checkCancellation()
                if let target {
                    try await movePlayhead(to: target, in: media)
                    try Task.checkCancellation()
                    seekTarget = nil
                }
                guard resume else { return }
                if let videoPlayer {
                    try await playVideo(videoPlayer, media: media)
                } else {
                    let track = media.haptics
                    try await engine.play(
                        track, from: track.sample(at: elapsed), volume: volume, position: position)
                }
            } catch is CancellationError {
                // Pausing and changing position interrupt the active run.
            } catch {
                if operationID == id {
                    refreshPosition(for: media)
                    errorMessage = error.localizedDescription
                }
            }
        }
    }

    private func movePlayhead(to target: TimeInterval, in media: PreparedMedia) async throws {
        if let videoPlayer {
            let time = CMTime(seconds: target, preferredTimescale: 60_000)
            let didSeek = await videoPlayer.seek(
                to: time, toleranceBefore: .zero, toleranceAfter: .zero)
            try Task.checkCancellation()
            guard didSeek else { throw VideoPlaybackError.cannotSeek }
            if target == media.duration {
                elapsed = target
            } else {
                refreshPosition(for: media)
            }
        } else {
            let sample = media.haptics.sample(at: target)
            position.withLock { $0 = PlaybackPosition(startSample: sample) }
            elapsed = media.haptics.time(atSample: sample)
        }
    }

    private func playVideo(_ player: AVPlayer, media: PreparedMedia) async throws {
        try Task.checkCancellation()
        player.play()

        try await withThrowingTaskGroup(of: Void.self) { group in
            let track = media.haptics
            if track.sample(at: elapsed) < track.sampleCount {
                group.addTask { [engine, position, volume] in
                    do {
                        try await engine.play(track, from: 0, volume: volume, position: position) {
                            guard player.timeControlStatus == .playing else { return nil }
                            return track.sample(at: player.currentTime().seconds)
                        }
                    } catch is CancellationError {
                    } catch {
                        await self.reportHapticError(error.localizedDescription)
                    }
                }
            }
            defer { group.cancelAll() }

            while true {
                try Task.checkCancellation()
                if player.status == .failed || player.currentItem?.status == .failed {
                    throw player.currentItem?.error ?? player.error ?? VideoPlaybackError.cannotPlay
                }
                refreshPosition(for: media)
                if player.timeControlStatus == .paused {
                    if media.duration - elapsed < 0.05 { elapsed = media.duration }
                    return
                }
                try await Task.sleep(for: .milliseconds(50))
            }
        }
    }

    private func reportHapticError(_ message: String) {
        if !Task.isCancelled { errorMessage = message }
    }

    func pause() {
        guard task != nil else { return }
        isPausing = true
        interruptPlayback()
    }

    private func interruptPlayback() {
        task?.cancel()
        videoPlayer?.pause()
        videoPlayer?.currentItem?.cancelPendingSeeks()
    }

    func stop() async {
        pause()
        await task?.value
    }
}

private enum VideoPlaybackError: LocalizedError {
    case cannotPlay
    case cannotSeek

    var errorDescription: String? {
        switch self {
        case .cannotPlay: "无法播放此视频。"
        case .cannotSeek: "无法跳转到指定播放位置。"
        }
    }
}
