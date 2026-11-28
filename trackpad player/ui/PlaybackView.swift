import AVFoundation
import AppKit
import Foundation
import QuartzCore
import SwiftUI

struct PlaybackView: View {
    let media: PreparedMedia
    @Binding var volume: Double
    let onBack: () -> Void

    @State private var session = PlaybackSession()
    @State private var scrubTime: TimeInterval?

    var body: some View {
        ZStack(alignment: .bottom) {
            if media.videoDuration != nil {
                Color.black
                if let player = session.videoPlayer {
                    VideoSurface(player: player)
                }
            } else {
                Color(red: 0.08, green: 0.10, blue: 0.14)
                Image(systemName: "waveform")
                    .font(.system(size: 52, weight: .light))
                    .foregroundStyle(.white.opacity(0.28))
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                    .padding(.bottom, 88)
                    .accessibilityHidden(true)
            }

            controls
                .frame(maxWidth: 520)
                .padding(18)
        }
        .navigationTitle(media.sourceURL.lastPathComponent)
        .toolbar {
            ToolbarItem(placement: .navigation) {
                Button("返回导入", systemImage: "chevron.left", action: returnToImport)
                    .labelStyle(.iconOnly)
                    .help("返回导入")
                    .accessibilityIdentifier("returnToImport")
            }

            ToolbarItem(placement: .primaryAction) {
                Button("切换全屏", systemImage: "arrow.up.left.and.arrow.down.right") {
                    NSApp.keyWindow?.toggleFullScreen(nil)
                }
                .labelStyle(.iconOnly)
                .help("切换全屏")
                .accessibilityIdentifier("toggleFullScreen")
            }
        }
        .onExitCommand {
            if let window = NSApp.keyWindow, window.styleMask.contains(.fullScreen) {
                window.toggleFullScreen(nil)
            } else {
                returnToImport()
            }
        }
        .task { session.prepareVideo(for: media) }
        .task(id: session.isPlaying) {
            guard media.videoDuration == nil else { return }
            while session.isPlaying && !Task.isCancelled {
                session.refreshPosition(for: media)
                try? await Task.sleep(for: .milliseconds(100))
            }
        }
        .onDisappear { session.pause() }
    }

    private var controls: some View {
        VStack(spacing: 9) {
            ZStack(alignment: .leading) {
                transport
                    .frame(maxWidth: .infinity)
                if !media.haptics.frames.isEmpty {
                    volumeSlider
                }
            }
            timeline
            if let message = session.errorMessage {
                Text(message)
                    .font(.callout)
                    .foregroundStyle(Color(red: 1, green: 0.72, blue: 0.65))
                    .frame(maxWidth: .infinity, alignment: .leading)
            }
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 11)
        .glassEffect(in: .rect(cornerRadius: 16))
        .environment(\.colorScheme, .dark)
        .tint(Color(red: 0.57, green: 0.76, blue: 1))
    }

    private var transport: some View {
        Button {
            if session.isPlaying {
                session.pause()
            } else {
                session.setVolume(volume)
                session.play(media)
            }
        } label: {
            Image(systemName: session.isPlaying ? "pause.fill" : "play.fill")
                .font(.system(size: 16, weight: .semibold))
                .foregroundStyle(.white)
                .frame(width: 42, height: 42)
                .glassEffect(.regular.interactive(), in: .circle)
                .contentShape(.circle)
        }
        .buttonStyle(.plain)
        .keyboardShortcut(.space, modifiers: [])
        .accessibilityLabel(session.isPlaying ? "暂停" : "播放")
        .help(session.isPlaying ? "暂停" : "播放")
        .disabled(session.isPausing || session.seekTarget != nil)
        .accessibilityIdentifier("togglePlayback")
    }

    private var volumeSlider: some View {
        HStack(spacing: 7) {
            Image(systemName: volume == 0 ? "speaker.slash.fill" : "speaker.wave.2.fill")
                .foregroundStyle(.white.opacity(0.75))
                .frame(width: 19)
                .accessibilityHidden(true)
            Slider(value: $volume, in: 0...100) {
                Text("触控板音量")
            }
            .labelsHidden()
            .accessibilityIdentifier("trackpadVolume")
            .onChange(of: volume) { _, value in session.setVolume(value) }
        }
        .frame(width: 112)
    }

    private var timeline: some View {
        HStack(spacing: 10) {
            Text(timeLabel(displayedTime))
                .accessibilityHidden(true)
            Slider(value: playhead, in: 0...media.duration, onEditingChanged: scrubbingChanged) {
                Text("播放进度")
            }
            .labelsHidden()
            .accessibilityValue("\(timeLabel(displayedTime)) / \(timeLabel(media.duration))")
            .accessibilityIdentifier("playbackProgress")
            Text(timeLabel(media.duration))
                .accessibilityHidden(true)
        }
        .font(.caption.monospacedDigit())
        .foregroundStyle(.white.opacity(0.75))
    }

    private var displayedTime: TimeInterval {
        scrubTime ?? session.seekTarget ?? session.elapsed
    }

    private var playhead: Binding<TimeInterval> {
        Binding {
            displayedTime
        } set: { time in
            if scrubTime != nil {
                scrubTime = time
            } else {
                session.seek(to: time, in: media)
            }
        }
    }

    private func scrubbingChanged(_ isEditing: Bool) {
        if isEditing {
            scrubTime = displayedTime
        } else if let scrubTime {
            session.seek(to: scrubTime, in: media)
            self.scrubTime = nil
        }
    }

    private func returnToImport() {
        Task {
            await session.stop()
            onBack()
        }
    }

    private func timeLabel(_ interval: TimeInterval) -> String {
        let seconds = Int(interval)
        if seconds >= 3600 {
            return String(format: "%d:%02d:%02d", seconds / 3600, seconds / 60 % 60, seconds % 60)
        }
        return String(format: "%02d:%02d", seconds / 60, seconds % 60)
    }
}

private struct VideoSurface: NSViewRepresentable {
    let player: AVPlayer

    func makeNSView(context: Context) -> PlayerView {
        let view = PlayerView()
        view.wantsLayer = true
        return view
    }

    func updateNSView(_ view: PlayerView, context: Context) {
        guard let layer = view.layer as? AVPlayerLayer, layer.player !== player else { return }
        layer.player = player
    }

    final class PlayerView: NSView {
        override func makeBackingLayer() -> CALayer {
            let layer = AVPlayerLayer()
            layer.videoGravity = .resizeAspect
            layer.backgroundColor = NSColor.black.cgColor
            return layer
        }
    }
}
