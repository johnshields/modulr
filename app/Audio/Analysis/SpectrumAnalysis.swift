/**
 * SpectrumAnalysis
 * Grades audio quality from the measured spectral cutoff.
 */

import Foundation
import SwiftUI

struct QualityVerdict: Hashable {
    let label: String
    let color: Color
    let detail: String
    var cutoffHz: Double? = nil
    var sampleRateHz: Double? = nil

    static let unknown = QualityVerdict(
        label: "Unknown",
        color: .gray,
        detail: "Not enough headroom in the source to score."
    )

    var rank: Int {
        switch label {
        case "Cooked": return 0
        case "Muddy":  return 1
        case "Punchy": return 2
        case "Crisp":  return 3
        default:       return -1
        }
    }

    var hasHealthyTop: Bool {
        guard let cutoff = cutoffHz, let sampleRate = sampleRateHz else { return false }
        let nyquist = sampleRate / 2
        let adjusted = min(SpectrumAnalysis.healthyCutoffHz, nyquist - 1000)
        return cutoff >= adjusted
    }

    enum BrightenAdvice {
        case replace, discard, neutral, harshnessWarning

        init(original: QualityVerdict?, brightened: QualityVerdict?) {
            guard let original, let brightened, original.rank >= 0, brightened.rank >= 0 else {
                self = .neutral
                return
            }
            if brightened.rank < original.rank {
                self = .discard
            } else if original.hasHealthyTop {
                self = .harshnessWarning
            } else {
                self = brightened.rank > original.rank ? .replace : .neutral
            }
        }
    }
}

enum SpectrumAnalysis {
    static let healthyCutoffHz: Double = 19_000

    private static let aacExtensions: Set<String> = ["m4a", "aac", "mp4"]
    private static let aacOffsetHz: Double = 1_500

    private static let punchyMinHz: Double = 19_500
    private static let muddyMinHz: Double = 17_500
    private static let cookedMinHz: Double = 15_500

    static func verdict(cutoffHz: Double, sampleRate: Double,
                        sourceURL: URL? = nil) -> QualityVerdict {
        let isAAC = sourceURL.map { aacExtensions.contains($0.pathExtension.lowercased()) } ?? false
        let offset: Double = isAAC ? aacOffsetHz : 0

        let punchy = punchyMinHz - offset
        let muddy  = muddyMinHz - offset
        let cooked = cookedMinHz - offset

        func build(_ label: String, _ color: Color, _ detail: String) -> QualityVerdict {
            QualityVerdict(label: label, color: color, detail: detail,
                           cutoffHz: cutoffHz, sampleRateHz: sampleRate)
        }

        if cutoffHz >= sampleRate / 2 - 500 {
            return build("Crisp",
                         Color(light: Color(red: 0.05, green: 0.58, blue: 0.27), dark: Color(red: 0.40, green: 0.95, blue: 0.55)),
                         "Full bandwidth to Nyquist.")
        }
        let shelf = "Hard shelf at \(Self.kHz(cutoffHz))"
        if cutoffHz >= punchy {
            return build("Punchy",
                         Color(light: Color(red: 0.33, green: 0.54, blue: 0.08), dark: Color(red: 0.65, green: 0.85, blue: 0.40)),
                         "\(shelf). 320 MP3 or transparent AAC.")
        }
        if cutoffHz >= muddy {
            return build("Muddy",
                         Color(light: Color(red: 0.68, green: 0.48, blue: 0.00), dark: Color(red: 0.95, green: 0.80, blue: 0.25)),
                         "\(shelf). Likely 192 to 256 kbps.")
        }
        if cutoffHz >= cooked {
            return build("Cooked",
                         Color(light: Color(red: 0.80, green: 0.16, blue: 0.13), dark: Color(red: 0.95, green: 0.35, blue: 0.30)),
                         "\(shelf). Likely 128 to 192 kbps.")
        }
        return build("Cooked",
                     Color(light: Color(red: 0.80, green: 0.16, blue: 0.13), dark: Color(red: 0.95, green: 0.35, blue: 0.30)),
                     "\(shelf). Likely 128 kbps or below.")
    }

    static func verdict(spectrum: SpectrumGenerator.Spectrum,
                        sourceURL: URL? = nil) -> QualityVerdict {
        guard spectrum.timeColumns > 0, spectrum.freqBins > 1 else { return .unknown }
        let profile = SpectrumGenerator.percentileProfile(
            data: spectrum.data, columns: spectrum.timeColumns, bins: spectrum.freqBins
        )
        let smoothed = SpectrumGenerator.smoothSpectrum(profile)
        let cutoff = SpectrumGenerator.detectCutoff(
            spectrum: smoothed, sampleRate: spectrum.sampleRate
        )
        return verdict(cutoffHz: cutoff, sampleRate: spectrum.sampleRate, sourceURL: sourceURL)
    }

    private static func kHz(_ hz: Double) -> String {
        String(format: "%.1f kHz", hz / 1000)
    }
}
