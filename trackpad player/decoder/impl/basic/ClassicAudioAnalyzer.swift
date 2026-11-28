import Accelerate
import Foundation

nonisolated struct ClassicAudioAnalyzer: AudioAnalyzer {
    func analyze(_ samples: [Float], progress: @escaping AudioPreparation.Progress) async throws
        -> [HapticFrame]
    {
        let sampleRate = HapticTrack.sampleRate
        try Task.checkCancellation()
        await progress(.analyzing, 0.2)

        let size = 512
        let binWidth = sampleRate / Double(size)
        let zeros = [Float](repeating: 0, count: size)
        var spectrumInput = zeros
        var real = zeros
        var imaginary = zeros
        var powers = [Float](repeating: 0, count: size / 2)
        let transform = try vDSP.DiscreteFourierTransform(
            count: size, direction: .forward, transformType: .complexComplex, ofType: Float.self
        )
        let window = (0..<size).map { index in
            0.5 - 0.5 * cos(2 * .pi * Float(index) / Float(size - 1))
        }
        let firstBin = max(1, Int(ceil(100 / binWidth)))
        let lastBin = min(powers.count - 2, Int(4000 / binWidth))

        let hop = HapticTrack.samplesPerFrame
        var frames: [HapticFrame] = []
        var peakRMS: Float = 0
        var lastPercent = 0
        frames.reserveCapacity((samples.count + hop - 1) / hop)

        for start in stride(from: 0, to: samples.count, by: hop) {
            try Task.checkCancellation()
            let end = min(start + hop, samples.count)
            let rms = vDSP.rootMeanSquare(samples[start..<end])
            var tones: [HapticTone] = []
            if rms > 0, firstBin <= lastBin {
                let windowStart = (start + end) / 2 - size / 2
                for index in spectrumInput.indices {
                    let sample = windowStart + index
                    spectrumInput[index] =
                        samples.indices.contains(sample) ? samples[sample] * window[index] : 0
                }
                transform.transform(
                    inputReal: spectrumInput, inputImaginary: zeros, outputReal: &real,
                    outputImaginary: &imaginary
                )
                for bin in 1..<powers.count {
                    powers[bin] = real[bin] * real[bin] + imaginary[bin] * imaginary[bin]
                }

                // Ignore peaks below one fifth of the loudest component's amplitude.
                let threshold = (powers.max() ?? 0) * 0.04
                let peaks = (firstBin...lastBin)
                    .filter { bin in
                        powers[bin] > threshold && powers[bin] > powers[bin - 1]
                            && powers[bin] >= powers[bin + 1]
                    }
                    .sorted { powers[$0] > powers[$1] }
                    .prefix(2)
                let magnitudes = peaks.map { Double(sqrt(powers[$0])) }
                let total = magnitudes.reduce(0, +)
                tones = zip(peaks, magnitudes).map { bin, magnitude in
                    HapticTone(frequencyHz: Double(bin) * binWidth, weight: magnitude / total)
                }
            }
            peakRMS = max(peakRMS, rms)
            frames.append(HapticFrame(tones: tones, strength: rms, sampleCount: end - start))

            let percent = end * 80 / samples.count
            if percent > lastPercent {
                lastPercent = percent
                await progress(.analyzing, 0.2 + Double(percent) / 80 * 0.8)
            }
        }

        return frames.map { frame in
            let relativeRMS = frame.strength / max(peakRMS, 1e-9)
            let strength = frame.tones.isEmpty || relativeRMS < 0.02 ? 0 : pow(relativeRMS, 0.45)
            return HapticFrame(
                tones: frame.tones, strength: strength, sampleCount: frame.sampleCount)
        }
    }
}
