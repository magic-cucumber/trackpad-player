import AVFAudio
import Foundation

nonisolated enum AudioPCMDecoder {
    static func decodeMono(
        _ url: URL,
        sampleRate: Double,
        progress: AudioPreparation.Progress
    ) async throws -> [Float] {
        try Task.checkCancellation()
        await progress(.decoding, 0)

        var samples: [Float] = []
        do {
            let file = try AVAudioFile(forReading: url)
            let source = file.processingFormat
            guard sampleRate.isFinite, sampleRate > 0,
                let target = AVAudioFormat(
                    commonFormat: .pcmFormatFloat32,
                    sampleRate: sampleRate,
                    channels: 1,
                    interleaved: false
                ), let converter = AVAudioConverter(from: source, to: target)
            else {
                throw DecodeError.conversionFailed
            }
            converter.downmix = true

            let input = AVAudioPCMBuffer(pcmFormat: source, frameCapacity: 4096)!
            let output = AVAudioPCMBuffer(pcmFormat: target, frameCapacity: 4096)!
            let sourceLength = file.length
            var framesRead: AVAudioFramePosition = 0
            var lastPercent = 0

            while true {
                try Task.checkCancellation()
                var readError: Error?
                var conversionError: NSError?
                output.frameLength = 0

                let status = converter.convert(to: output, error: &conversionError) {
                    packetCount, inputStatus in
                    let remaining = sourceLength - framesRead
                    guard remaining > 0 else {
                        inputStatus.pointee = .endOfStream
                        return nil
                    }

                    do {
                        let count = min(Int64(packetCount), Int64(input.frameCapacity), remaining)
                        try file.read(into: input, frameCount: AVAudioFrameCount(count))
                        if input.frameLength > 0 {
                            framesRead += AVAudioFramePosition(input.frameLength)
                            inputStatus.pointee = .haveData
                            return input
                        }
                    } catch {
                        readError = error
                    }
                    inputStatus.pointee = .endOfStream
                    return nil
                }

                if let readError { throw readError }
                if let conversionError { throw conversionError }
                if status == .error { throw DecodeError.conversionFailed }

                samples.append(
                    contentsOf: UnsafeBufferPointer(
                        start: output.floatChannelData![0],
                        count: Int(output.frameLength)
                    ))

                let fraction = Double(framesRead) / Double(max(1, sourceLength))
                let percent = min(20, Int(fraction * 20))
                if percent > lastPercent {
                    lastPercent = percent
                    await progress(.decoding, Double(percent) / 20 * 0.2)
                }
                if status == .endOfStream { break }
            }
        }

        return samples
    }

    private enum DecodeError: LocalizedError {
        case conversionFailed

        var errorDescription: String? { "无法转换此音频文件。" }
    }
}
