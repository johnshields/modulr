import Foundation
import Accelerate
import AVFoundation

/**
 * SpectrumGenerator
 * Offline STFT via vDSP (Accelerate). `generate(url:)` builds the full time x
 * frequency dB matrix (SpectrumSheet); `findCutoff(url:)` finds the hard lossy
 * shelf used by QualityCache. Both share `iterateSTFT`: 4096-sample Hann window,
 * 50% overlap, dB-clamped to [minDB, maxDB].
 */
enum SpectrumGenerator {
    static let fftSize = 4096
    static let hopSize = 2048
    static let minDB: Float = -120
    static let maxDB: Float = 0

    struct Spectrum {
        let timeColumns: Int
        let freqBins: Int
        let data: [Float]
        let sampleRate: Double
        let duration: TimeInterval
    }

    enum GenerateError: Error { case openFailed, allocFailed, readFailed }

    // Full spectrum for visualization.
    static func generate(url: URL) async throws -> Spectrum {
        let pcm = try loadMonoPCM(url: url)
        let bins = fftSize / 2
        let numWindows = max(1, (pcm.frames - fftSize) / hopSize + 1)
        var output = [Float](repeating: minDB, count: numWindows * bins)

        try iterateSTFT(mono: pcm.mono, frames: pcm.frames, stride: 1) { index, magsDB in
            let offset = index * bins
            for b in 0..<bins {
                output[offset + b] = magsDB[b]
            }
        }

        return Spectrum(
            timeColumns: numWindows,
            freqBins: bins,
            data: output,
            sampleRate: pcm.sampleRate,
            duration: Double(pcm.frames) / pcm.sampleRate
        )
    }

    struct CutoffResult { let cutoffHz: Double; let sampleRate: Double }

    // Detect the spectral cutoff (Hz): average across time, smooth, find the hard shelf.
    static func findCutoff(url: URL, windowStride: Int = 4) throws -> CutoffResult {
        let pcm = try loadMonoPCM(url: url)
        let bins = fftSize / 2
        var flat: [Float] = []
        let windows = max(0, (pcm.frames - fftSize) / hopSize + 1)
        flat.reserveCapacity(((windows + windowStride - 1) / windowStride) * bins)
        var windowCount = 0

        try iterateSTFT(mono: pcm.mono, frames: pcm.frames, stride: windowStride) { _, magsDB in
            flat.append(contentsOf: magsDB)
            windowCount += 1
        }
        guard windowCount > 0 else {
            return CutoffResult(cutoffHz: pcm.sampleRate / 2, sampleRate: pcm.sampleRate)
        }

        let profile = Self.percentileProfile(data: flat, columns: windowCount, bins: bins)
        let smoothed = Self.smoothSpectrum(profile)
        let cutoff = Self.detectCutoff(spectrum: smoothed, sampleRate: pcm.sampleRate)
        return CutoffResult(cutoffHz: cutoff, sampleRate: pcm.sampleRate)
    }

    // Per-bin 90th percentile over time.
    static func percentileProfile(data: [Float], columns: Int, bins: Int,
                                  pct: Double = 0.90) -> [Float] {
        guard columns > 0 else { return [Float](repeating: minDB, count: bins) }
        var out = [Float](repeating: minDB, count: bins)
        var col = [Float](repeating: 0, count: columns)
        let idx = Int(Double(columns - 1) * pct)
        for b in 0..<bins {
            for c in 0..<columns { col[c] = data[c * bins + b] }
            out[b] = select(&col, at: idx)
        }
        return out
    }

    // Three-way partition skips equal values, common at the noise floor.
    private static func select(_ values: inout [Float], at index: Int) -> Float {
        var low = 0
        var high = values.count
        while high - low > 1 {
            let pivot = values[low + (high - low) / 2]
            var left = low
            var right = high
            var current = low
            while current < right {
                if values[current] < pivot {
                    values.swapAt(current, left)
                    left += 1
                    current += 1
                } else if values[current] > pivot {
                    right -= 1
                    values.swapAt(current, right)
                } else {
                    current += 1
                }
            }
            if index < left { high = left }
            else if index >= right { low = right }
            else { return pivot }
        }
        return values[index]
    }

    // Highest hard shelf (>= 20 dB drop over 1 kHz into a flat floor), else Nyquist.
    static func detectCutoff(spectrum: [Float], sampleRate: Double) -> Double {
        let bins = spectrum.count
        guard bins > 16 else { return sampleRate / 2 }
        let nyquist = sampleRate / 2
        let hzPerBin = nyquist / Double(bins - 1)
        let band = max(3, Int(1000 / hzPerBin))
        var b = bins - 1 - band
        while b > band {
            let signal = median(spectrum[(b - band)..<b])
            let floor = median(spectrum[b..<(b + band)])
            if signal - floor >= 20 { return Double(b) * hzPerBin }
            b -= 1
        }
        return nyquist
    }

    private static func median(_ slice: ArraySlice<Float>) -> Float {
        let sorted = slice.sorted()
        return sorted[sorted.count / 2]
    }

    static func smoothSpectrum(_ values: [Float]) -> [Float] {
        let width = max(5, values.count / 100)
        return movingAverage(values, width: width)
    }

    private static func movingAverage(_ values: [Float], width: Int) -> [Float] {
        guard width > 1, values.count > width else { return values }
        var out = [Float](repeating: 0, count: values.count)
        let half = width / 2
        var sum: Float = 0
        // Prime sum with the first `width` samples.
        for i in 0..<min(width, values.count) { sum += values[i] }
        for i in 0..<values.count {
            if i > half, i + half - width >= 0 {
                sum -= values[i + half - width]
            }
            if i + half < values.count, i > 0 {
                sum += values[i + half]
            }
            let denom = Float(min(width, values.count))
            out[i] = sum / denom
        }
        return out
    }

    private struct MonoPCM {
        let mono: [Float]
        let frames: Int
        let sampleRate: Double
    }

    private static func loadMonoPCM(url: URL) throws -> MonoPCM {
        let file = try AVAudioFile(forReading: url)
        let format = file.processingFormat
        let totalFrames = AVAudioFrameCount(file.length)
        guard totalFrames > 0,
              let buffer = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: totalFrames)
        else { throw GenerateError.allocFailed }
        try file.read(into: buffer)
        guard let channelData = buffer.floatChannelData else { throw GenerateError.readFailed }
        let frames = Int(buffer.frameLength)
        let channels = Int(format.channelCount)
        let mono = downmix(channelData: channelData, frames: frames, channels: channels)
        return MonoPCM(mono: mono, frames: frames, sampleRate: format.sampleRate)
    }

    // Runs the STFT and yields each window's dB magnitudes (length `bins`)
    // to `onWindow`. `stride` skips windows (1 = every window).
    private static func iterateSTFT(
        mono: [Float],
        frames: Int,
        stride: Int,
        onWindow: (_ windowIndex: Int, _ magnitudesDB: [Float]) -> Void
    ) throws {
        let log2n = vDSP_Length(log2(Float(fftSize)))
        guard let setup = vDSP_create_fftsetup(log2n, FFTRadix(kFFTRadix2))
        else { throw GenerateError.allocFailed }
        defer { vDSP_destroy_fftsetup(setup) }

        var window = [Float](repeating: 0, count: fftSize)
        vDSP_hann_window(&window, vDSP_Length(fftSize), Int32(vDSP_HANN_NORM))

        let bins = fftSize / 2
        let numWindows = max(1, (frames - fftSize) / hopSize + 1)

        var realp = [Float](repeating: 0, count: bins)
        var imagp = [Float](repeating: 0, count: bins)
        var windowed = [Float](repeating: 0, count: fftSize)
        var magsSq = [Float](repeating: 0, count: bins)

        var w = 0
        while w < numWindows {
            let start = w * hopSize
            guard start + fftSize <= frames else { break }
            vDSP_vmul(mono.withUnsafeBufferPointer { $0.baseAddress! + start }, 1,
                      window, 1, &windowed, 1, vDSP_Length(fftSize))

            realp.withUnsafeMutableBufferPointer { rPtr in
                imagp.withUnsafeMutableBufferPointer { iPtr in
                    var split = DSPSplitComplex(realp: rPtr.baseAddress!,
                                                imagp: iPtr.baseAddress!)
                    windowed.withUnsafeBufferPointer { wPtr in
                        wPtr.baseAddress!.withMemoryRebound(
                            to: DSPComplex.self, capacity: bins
                        ) { cPtr in
                            vDSP_ctoz(cPtr, 2, &split, 1, vDSP_Length(bins))
                        }
                    }
                    vDSP_fft_zrip(setup, &split, 1, log2n, FFTDirection(FFT_FORWARD))
                    vDSP_zvmags(&split, 1, &magsSq, 1, vDSP_Length(bins))

                    var one: Float = 1
                    vDSP_vdbcon(magsSq, 1, &one, &magsSq, 1, vDSP_Length(bins), 0)
                    for b in 0..<bins {
                        magsSq[b] = max(minDB, min(maxDB, magsSq[b]))
                    }
                }
            }
            onWindow(w, magsSq)
            w += stride
        }
    }

    private static func downmix(
        channelData: UnsafePointer<UnsafeMutablePointer<Float>>,
        frames: Int, channels: Int
    ) -> [Float] {
        var mono = [Float](repeating: 0, count: frames)
        if channels == 1 {
            mono.withUnsafeMutableBufferPointer { dst in
                dst.baseAddress!.update(from: channelData[0], count: frames)
            }
            return mono
        }
        let scale = 1.0 / Float(channels)
        for c in 0..<channels {
            let src = channelData[c]
            mono.withUnsafeMutableBufferPointer { dst in
                vDSP_vsma(src, 1, [scale], dst.baseAddress!, 1,
                          dst.baseAddress!, 1, vDSP_Length(frames))
            }
        }
        return mono
    }
}

/**
 * SpectrumImageRenderer
 * Turns a Spectrum into a CGImage. Each pixel (x, y) maps to one time column +
 * one linearly-spaced frequency bin (Spek convention).
 */
enum SpectrumImageRenderer {
    static func render(_ spectrum: SpectrumGenerator.Spectrum,
                       width: Int, height: Int) -> CGImage? {
        guard width > 0, height > 0,
              spectrum.timeColumns > 0, spectrum.freqBins > 1 else { return nil }
        var pixels = [UInt8](repeating: 0, count: width * height * 4)

        let timeScale = Float(spectrum.timeColumns) / Float(width)
        let freqScale = Float(spectrum.freqBins - 1) / Float(height - 1)

        for x in 0..<width {
            let col = min(spectrum.timeColumns - 1, Int(Float(x) * timeScale))
            for y in 0..<height {
                let bin = min(spectrum.freqBins - 1,
                              Int(Float(height - 1 - y) * freqScale))
                let db = spectrum.data[col * spectrum.freqBins + bin]
                let v = (db - SpectrumGenerator.minDB) /
                    (SpectrumGenerator.maxDB - SpectrumGenerator.minDB)
                let (r, g, b) = palette(max(0, min(1, v)))
                let i = (y * width + x) * 4
                pixels[i] = r; pixels[i + 1] = g; pixels[i + 2] = b; pixels[i + 3] = 255
            }
        }

        let data = Data(pixels)
        guard let provider = CGDataProvider(data: data as CFData) else { return nil }
        return CGImage(
            width: width, height: height,
            bitsPerComponent: 8, bitsPerPixel: 32,
            bytesPerRow: width * 4,
            space: CGColorSpaceCreateDeviceRGB(),
            bitmapInfo: CGBitmapInfo(rawValue: CGImageAlphaInfo.premultipliedLast.rawValue),
            provider: provider,
            decode: nil, shouldInterpolate: false, intent: .defaultIntent
        )
    }

    private static let paletteStops: [(Float, Float, Float, Float)] = [
        (0.00, 0,   0,   0),
        (0.08, 25,  50,  160),
        (0.18, 30,  170, 185),
        (0.34, 45,  200, 70),
        (0.58, 230, 210, 40),
        (0.80, 245, 140, 30),
        (1.00, 235, 35,  45),
    ]

    static func palette(_ v: Float) -> (UInt8, UInt8, UInt8) {
        let clamped = max(0, min(1, v))
        for i in 0..<(paletteStops.count - 1) {
            let a = paletteStops[i], b = paletteStops[i + 1]
            if clamped <= b.0 {
                let t = (clamped - a.0) / (b.0 - a.0)
                let r = a.1 + (b.1 - a.1) * t
                let g = a.2 + (b.2 - a.2) * t
                let bl = a.3 + (b.3 - a.3) * t
                return (UInt8(r), UInt8(g), UInt8(bl))
            }
        }
        let last = paletteStops.last!
        return (UInt8(last.1), UInt8(last.2), UInt8(last.3))
    }
}
