import os

nonisolated struct PlaybackPosition: Sendable {
    let startSample: Int
    var startTime: ContinuousClock.Instant? = nil
    var endSample = 0

    func sample(at instant: ContinuousClock.Instant) -> Int {
        guard let startTime, instant > startTime else { return startSample }
        let elapsed = startTime.duration(to: instant).components
        let rate = Int64(HapticTrack.sampleRate)
        let played = Int(
            elapsed.seconds * rate + elapsed.attoseconds / (1_000_000_000_000_000_000 / rate))
        return min(endSample, startSample + played)
    }
}

actor PlaybackEngine {
    func play(
        _ track: HapticTrack,
        from startSample: Int,
        volume: OSAllocatedUnfairLock<Float>,
        position: OSAllocatedUnfairLock<PlaybackPosition>,
        mediaSample: (@Sendable () -> Int?)? = nil
    ) async throws {
        try Task.checkCancellation()
        guard startSample < track.sampleCount else { return }
        let actuator = try TrackpadActuator()

        let clock = ContinuousClock()
        if mediaSample == nil {
            let startTime = clock.now
            position.withLock {
                $0 = PlaybackPosition(
                    startSample: startSample, startTime: startTime, endSample: track.sampleCount)
            }
        }
        defer {
            if mediaSample == nil {
                let now = clock.now
                position.withLock { $0 = PlaybackPosition(startSample: $0.sample(at: now)) }
            }
            // Keep the motor open until the final pulse ends.
            withExtendedLifetime(actuator) {}
        }

        var nextSample = startSample
        while true {
            try Task.checkCancellation()
            let sample: Int
            if let mediaSample {
                guard let current = mediaSample() else {
                    try await clock.sleep(for: .milliseconds(10))
                    continue
                }
                sample = current
            } else {
                let now = clock.now
                sample = position.withLock { $0.sample(at: now) }
            }

            guard sample < track.sampleCount else { return }
            if sample < nextSample {
                let wait = track.time(atSample: nextSample - sample)
                try await clock.sleep(for: .seconds(wait), tolerance: .microseconds(500))
                continue
            }

            let index = track.frame(containingSample: sample)
            let frame = track.frames[index]
            nextSample = track.sample(atFrame: index + 1)
            let strength = frame.strength * volume.withLock { $0 }
            if strength > 0 {
                let milliseconds = track.time(atSample: nextSample - sample) * 1000
                try actuator.play(
                    frame.tones, durationMilliseconds: milliseconds, strength: strength)
            }
        }
    }
}
