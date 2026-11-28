import Foundation

struct HapticTone: Sendable {
    let frequencyHz: Double
    let weight: Double
}

struct HapticFrame: Sendable {
    let tones: [HapticTone]
    let strength: Float
    let sampleCount: Int
}

nonisolated struct HapticTrack: Sendable, Hashable {
    static let sampleRate = 16_000.0
    static let samplesPerFrame = 160

    let id = UUID()
    let frames: [HapticFrame]
    private let frameOffsets: [Int]

    init(frames: [HapticFrame]) {
        self.frames = frames
        var offsets = [0]
        offsets.reserveCapacity(frames.count + 1)
        for frame in frames {
            offsets.append(offsets[offsets.count - 1] + frame.sampleCount)
        }
        frameOffsets = offsets
    }

    var sampleCount: Int { frameOffsets[frames.count] }

    var duration: TimeInterval { time(atSample: sampleCount) }

    func time(atSample sample: Int) -> TimeInterval {
        Double(sample) / Self.sampleRate
    }

    func sample(at time: TimeInterval) -> Int {
        guard time.isFinite, time > 0 else { return 0 }
        guard time < duration else { return sampleCount }
        return Int((time * Self.sampleRate).rounded())
    }

    func sample(atFrame index: Int) -> Int {
        frameOffsets[index]
    }

    func frame(containingSample sample: Int) -> Int {
        guard sample < sampleCount else { return frames.count }

        var lower = 0
        var upper = frames.count
        while upper - lower > 1 {
            let middle = lower + (upper - lower) / 2
            if frameOffsets[middle] <= sample {
                lower = middle
            } else {
                upper = middle
            }
        }
        return lower
    }

    static func == (lhs: Self, rhs: Self) -> Bool {
        lhs.id == rhs.id
    }

    func hash(into hasher: inout Hasher) {
        hasher.combine(id)
    }
}
