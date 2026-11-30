import Foundation
import AVFoundation

/// 在线播放的十段均衡器：通过 MTAudioProcessingTap 在 AVPlayer 的音频管线里处理 PCM，
/// 切换音效只更新增益系数（音频线程实时读取），不会打断播放。
final class AudioEQTap {
    static let bandFreqs: [Float] = [31, 62, 125, 250, 500, 1000, 2000, 4000, 8000, 16000]
    static let bandCount = 10
    private static let maxChannels = 8
    private static let q: Float = 1.0

    private let lock = NSLock()
    private var coeffs = [Float](repeating: 0, count: bandCount * 5)   // b0 b1 b2 a1 a2（已归一化）
    private var activeCoeffs = [Float](repeating: 0, count: bandCount * 5)
    private var states = [Float](repeating: 0, count: maxChannels * bandCount * 2)
    private var sampleRate: Float = 44100
    private var gains: [Float] = Array(repeating: 0, count: bandCount)

    func prepare(sampleRate: Float, channels: Int) {
        self.sampleRate = max(8000, sampleRate)
        lock.lock()
        states = [Float](repeating: 0, count: Self.maxChannels * Self.bandCount * 2)
        recomputeLocked()
        lock.unlock()
    }

    /// 增益单位 dB
    func setGains(_ newGains: [Float]) {
        lock.lock()
        gains = Array(newGains.prefix(Self.bandCount)) + Array(repeating: 0, count: max(0, Self.bandCount - newGains.count))
        recomputeLocked()
        activeCoeffs = coeffs
        lock.unlock()
    }

    private func recomputeLocked() {
        for band in 0..<Self.bandCount {
            let (b0, b1, b2, a1, a2) = Self.peaking(freq: Self.bandFreqs[band], gainDb: gains[band], q: Self.q, sampleRate: sampleRate)
            coeffs[band * 5 + 0] = b0
            coeffs[band * 5 + 1] = b1
            coeffs[band * 5 + 2] = b2
            coeffs[band * 5 + 3] = a1
            coeffs[band * 5 + 4] = a2
        }
    }

    private static func peaking(freq: Float, gainDb: Float, q: Float, sampleRate: Float) -> (Float, Float, Float, Float, Float) {
        let A = powf(10, gainDb / 40)
        let w0 = 2 * Float.pi * freq / sampleRate
        let alpha = sinf(w0) / (2 * q)
        let cosw = cosf(w0)
        let b0 = 1 + alpha * A
        let b1 = -2 * cosw
        let b2 = 1 - alpha * A
        let a0 = 1 + alpha / A
        let a1 = -2 * cosw
        let a2 = 1 - alpha / A
        return (b0 / a0, b1 / a0, b2 / a0, a1 / a0, a2 / a0)
    }

    /// 在音频线程调用：处理 float32 PCM（交错或非交错）
    func process(_ abl: UnsafeMutablePointer<AudioBufferList>, frames: Int) {
        if !lock.try() { return }
        let c = activeCoeffs
        let bandCountLocal = Self.bandCount
        let maxChLocal = Self.maxChannels
        lock.unlock()
        let buffers = UnsafeMutableAudioBufferListPointer(abl)
        let n = Int(buffers.count)
        if n <= 0 { return }
        // 非交错：每通道一个 buffer
        if n > 1 {
            let chCount = min(n, maxChLocal)
            for ch in 0..<chCount {
                guard let raw = buffers[ch].mData?.assumingMemoryBound(to: Float.self) else { continue }
                let samples = min(frames, Int(buffers[ch].mDataByteSize) / MemoryLayout<Float>.size)
                processChannel(raw, samples: samples, ch: ch, coeffs: c, bandCount: bandCountLocal, maxCh: maxChLocal)
            }
            return
        }
        // 交错：单 buffer 多通道
        guard let raw = buffers[0].mData?.assumingMemoryBound(to: Float.self) else { return }
        let total = min(frames, Int(buffers[0].mDataByteSize) / MemoryLayout<Float>.size)
        let chCount = max(1, min(maxChLocal, Int(abl.pointee.mBuffers.mNumberChannels)))
        if chCount <= 1 {
            processChannel(raw, samples: total, ch: 0, coeffs: c, bandCount: bandCountLocal, maxCh: maxChLocal)
            return
        }
        // 逐通道处理（按帧步进，处理完一个通道再下一个）
        for ch in 0..<chCount {
            var idx = ch
            var frame = 0
            let perFrame = chCount
            // 用临时缓冲处理该通道
            var tmp = [Float](repeating: 0, count: total)
            while frame < frames && idx < total {
                tmp[frame] = raw[idx]
                frame += 1
                idx += perFrame
            }
            processChannel(&tmp, samples: frame, ch: ch, coeffs: c, bandCount: bandCountLocal, maxCh: maxChLocal)
            frame = 0
            idx = ch
            while frame < frames && idx < total {
                raw[idx] = tmp[frame]
                frame += 1
                idx += perFrame
            }
        }
    }

    private func processChannel(_ data: UnsafeMutablePointer<Float>, samples: Int, ch: Int, coeffs: [Float], bandCount: Int, maxCh: Int) {
        if samples <= 0 { return }
        for i in 0..<samples {
            var x = data[i]
            for band in 0..<bandCount {
                let b0 = coeffs[band * 5 + 0]
                let b1 = coeffs[band * 5 + 1]
                let b2 = coeffs[band * 5 + 2]
                let a1 = coeffs[band * 5 + 3]
                let a2 = coeffs[band * 5 + 4]
                let sBase = (ch * bandCount + band) * 2
                let z1 = states[sBase]
                let z2 = states[sBase + 1]
                let y = b0 * x + z1
                states[sBase] = b1 * x - a1 * y + z2
                states[sBase + 1] = b2 * x - a2 * y
                x = y
            }
            data[i] = x
        }
    }
}

// MARK: - MTAudioProcessingTap 回调

func tapInit(tap: MTAudioProcessingTap, clientInfo: UnsafeMutableRawPointer?, tapStorageOut: UnsafeMutablePointer<UnsafeMutableRawPointer?>) {
    tapStorageOut.pointee = clientInfo
}

func tapFinalize(tap: MTAudioProcessingTap) {
}

func tapPrepare(tap: MTAudioProcessingTap, maxFrames: CMItemCount, processingFormat: UnsafePointer<AudioStreamBasicDescription>) {
    let storage = MTAudioProcessingTapGetStorage(tap)
    let processor = Unmanaged<AudioEQTap>.fromOpaque(storage).takeUnretainedValue()
    let asbd = processingFormat.pointee
    processor.prepare(sampleRate: Float(asbd.mSampleRate), channels: Int(asbd.mChannelsPerFrame))
}

func tapUnprepare(tap: MTAudioProcessingTap) {
}

func tapProcess(tap: MTAudioProcessingTap, numberFrames: CMItemCount, flags: MTAudioProcessingTapFlags, bufferListInOut: UnsafeMutablePointer<AudioBufferList>, numberFramesOut: UnsafeMutablePointer<CMItemCount>, flagsOut: UnsafeMutablePointer<MTAudioProcessingTapFlags>) {
    let status = MTAudioProcessingTapGetSourceAudio(tap, numberFrames, bufferListInOut, flagsOut, nil, numberFramesOut)
    if status != noErr { return }
    let storage = MTAudioProcessingTapGetStorage(tap)
    let processor = Unmanaged<AudioEQTap>.fromOpaque(storage).takeUnretainedValue()
    processor.process(bufferListInOut, frames: Int(numberFramesOut.pointee))
}
