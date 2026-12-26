import Foundation
import AVFoundation

/**
 * WaveSlice
 * One downsampled column of the waveform: overall peak for bar height plus
 * per-band energy (low/mid/high) normalized 0...1 for rekordbox-style RGB.
 */
struct WaveSlice {
    let peak: Float
    let low: Float
    let mid: Float
    let high: Float
}

/**
 * WaveformLoader
 * Reads an audio file, splits it into three frequency bands with one-pole
 * crossovers, and returns slices at a fixed rate carrying both amplitude and
 * per-band energy for an RGB waveform render.
 */
enum WaveformLoader {
    // Slices for each second of audio, the resolution of rekordbox's detailed waveform.
    static let slicesPerSecond = 150.0

    static func slices(from url: URL) async -> [WaveSlice] {
        await WaveformCache.shared.slices(for: url)
    }

    fileprivate static func decode(_ url: URL) -> [WaveSlice] {
        guard let file = try? AVAudioFile(forReading: url) else { return [] }
        let format = file.processingFormat
        let frameCount = AVAudioFrameCount(file.length)
        guard let buffer = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: frameCount) else { return [] }
        do { try file.read(into: buffer) } catch { return [] }
        guard let channelData = buffer.floatChannelData?[0] else { return [] }

        let total = Int(buffer.frameLength)
        guard total > 0 else { return [] }
        let bucket = max(1, Int(format.sampleRate / slicesPerSecond))

        let fs = Float(format.sampleRate)
        let aLow = onePole(cutoff: 300, sampleRate: fs)
        let aMid = onePole(cutoff: 2800, sampleRate: fs)

        var lpLow: Float = 0
        var lpMid: Float = 0
        var slices: [WaveSlice] = []
        slices.reserveCapacity(total / bucket + 1)

        var peakAcc: Float = 0
        var lowAcc: Float = 0, midAcc: Float = 0, highAcc: Float = 0
        var n = 0
        var lowMax: Float = 0.0001, midMax: Float = 0.0001, highMax: Float = 0.0001

        func flush() {
            let l = (lowAcc / Float(n)).squareRoot()
            let m = (midAcc / Float(n)).squareRoot()
            let h = (highAcc / Float(n)).squareRoot()
            lowMax = max(lowMax, l); midMax = max(midMax, m); highMax = max(highMax, h)
            slices.append(WaveSlice(peak: peakAcc, low: l, mid: m, high: h))
            peakAcc = 0; lowAcc = 0; midAcc = 0; highAcc = 0; n = 0
        }

        var i = 0
        while i < total {
            let x = channelData[i]
            lpLow += aLow * (x - lpLow)
            lpMid += aMid * (x - lpMid)
            let low = lpLow
            let mid = lpMid - lpLow
            let high = x - lpMid

            peakAcc = max(peakAcc, abs(x))
            lowAcc += low * low
            midAcc += mid * mid
            highAcc += high * high
            n += 1

            if n >= bucket { flush() }
            i += 1
        }
        if n > 0 { flush() }

        let invL = 1 / lowMax, invM = 1 / midMax, invH = 1 / highMax
        return slices.map {
            WaveSlice(peak: $0.peak,
                      low: min(1, $0.low * invL),
                      mid: min(1, $0.mid * invM),
                      high: min(1, $0.high * invH))
        }
    }

    private static func onePole(cutoff fc: Float, sampleRate fs: Float) -> Float {
        guard fs > 0 else { return 1 }
        return 1 / (1 + fs / (2 * .pi * fc))
    }
}

/**
 * WaveformCache
 * Keeps decoded waveforms by file path and modification date, and shares one decode between views asking for the same file.
 */
private actor WaveformCache {
    static let shared = WaveformCache()

    private final class Entry {
        let slices: [WaveSlice]
        init(_ slices: [WaveSlice]) { self.slices = slices }
    }

    private let stored = NSCache<NSString, Entry>()
    private var loading: [String: Task<[WaveSlice], Never>] = [:]

    func slices(for url: URL) async -> [WaveSlice] {
        let key = Self.key(url)
        if let hit = stored.object(forKey: key as NSString) { return hit.slices }
        if let task = loading[key] { return await task.value }
        let task = Task.detached(priority: .userInitiated) { WaveformLoader.decode(url) }
        loading[key] = task
        let slices = await task.value
        loading[key] = nil
        if !slices.isEmpty { stored.setObject(Entry(slices), forKey: key as NSString) }
        return slices
    }

    private static func key(_ url: URL) -> String {
        let modified = (try? url.resourceValues(forKeys: [.contentModificationDateKey]))?.contentModificationDate
        return "\(url.path)|\(modified?.timeIntervalSince1970 ?? 0)"
    }
}
