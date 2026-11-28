import AVFoundation
import CoreMedia
import Foundation

nonisolated enum VideoAudioDecoder {
    static func decodeMono(
        _ asset: AVAsset, track: AVAssetTrack, duration: TimeInterval,
        progress: AudioPreparation.Progress
    ) async throws -> [Float] {
        try Task.checkCancellation()
        await progress(.decoding, 0)

        let rate = HapticTrack.sampleRate
        guard let sampleLimit = Int(exactly: ceil(duration * rate)) else {
            throw DecodingError.invalidAudio
        }
        let reader = try AVAssetReader(asset: asset)
        let output = AVAssetReaderAudioMixOutput(
            audioTracks: [track],
            audioSettings: [
                AVFormatIDKey: kAudioFormatLinearPCM,
                AVSampleRateKey: rate,
                AVNumberOfChannelsKey: 1,
                AVLinearPCMBitDepthKey: 32,
                AVLinearPCMIsFloatKey: true,
                AVLinearPCMIsNonInterleaved: false,
            ])
        guard reader.canAdd(output) else { throw DecodingError.invalidAudio }
        let provider = reader.outputProvider(for: output)
        try reader.start()
        defer { reader.cancelReading() }

        var samples: [Float] = []
        var lastPercent = 0
        while let buffer = try await provider.next() {
            try Task.checkCancellation()
            guard let pcm = CMReadySampleBuffer<CMReadOnlyDataBlockBuffer>(buffer),
                pcm.presentationTimeStamp.isNumeric
            else { throw DecodingError.invalidAudio }

            // Track edits can leave silence or overlapping samples on the movie timeline.
            let timestamp = pcm.presentationTimeStamp.convertScale(
                CMTimeScale(rate), method: .roundHalfAwayFromZero)
            let start = max(-pcm.sampleCount, Int(clamping: timestamp.value))
            let writeOffset = max(samples.count, start)
            guard writeOffset < sampleLimit else { break }
            let skip = writeOffset - start
            let count = min(pcm.sampleCount - skip, sampleLimit - writeOffset)
            guard count > 0 else { continue }
            samples.append(contentsOf: repeatElement(0, count: writeOffset + count - samples.count))
            try samples.withUnsafeMutableBufferPointer { destination in
                var bufferList = AudioBufferList(
                    mNumberBuffers: 1,
                    mBuffers: AudioBuffer(
                        mNumberChannels: 1,
                        mDataByteSize: UInt32(count * MemoryLayout<Float>.stride),
                        mData: destination.baseAddress?.advanced(by: writeOffset)))
                try pcm.copyPCMData(fromRange: skip..<(skip + count), into: &bufferList)
            }

            let percent = Int(Double(samples.count) / Double(sampleLimit) * 20)
            if percent > lastPercent {
                lastPercent = percent
                await progress(.decoding, Double(percent) / 100)
            }
        }
        return samples
    }

    private enum DecodingError: LocalizedError {
        case invalidAudio

        var errorDescription: String? { "无法分离此视频的音轨。" }
    }
}
