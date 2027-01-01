/**
 * PlaylistSort
 * Orders playlist tracks by tempo, key or title.
 */

import Foundation

enum PlaylistSort: CaseIterable, Identifiable {
    case bpmAscending, bpmDescending, key, bpmUpKeysMatched, bpmDownKeysMatched, title, reverse

    var id: Self { self }

    var label: String {
        switch self {
        case .bpmAscending: return "BPM ascending"
        case .bpmDescending: return "BPM descending"
        case .key: return "Key"
        case .bpmUpKeysMatched: return "BPM up, keys matched"
        case .bpmDownKeysMatched: return "BPM down, keys matched"
        case .title: return "Title"
        case .reverse: return "Reverse"
        }
    }

    func apply(to tracks: [Track]) -> [Track] {
        switch self {
        case .bpmAscending: return Self.byTempo(tracks, rising: true)
        case .bpmDescending: return Self.byTempo(tracks, rising: false)
        case .key: return Self.aroundWheel(tracks)
        case .bpmUpKeysMatched: return Self.keysMatched(Self.byTempo(tracks, rising: true))
        case .bpmDownKeysMatched: return Self.keysMatched(Self.byTempo(tracks, rising: false))
        case .title: return tracks.sorted { $0.title < $1.title }
        case .reverse: return tracks.reversed()
        }
    }

    private static let unkeyedStep = Int.max
    private static let matchedStep = 2

    private static func byTempo(_ tracks: [Track], rising: Bool) -> [Track] {
        tracks.sorted { rising ? $0.bpmSort < $1.bpmSort : $0.bpmSort > $1.bpmSort }
    }

    private static func aroundWheel(_ tracks: [Track]) -> [Track] {
        tracks.sorted {
            let a = $0.wheelPosition ?? unkeyedStep, b = $1.wheelPosition ?? unkeyedStep
            return a == b ? $0.bpmSort < $1.bpmSort : a < b
        }
    }

    private static func keysMatched(_ byTempo: [Track]) -> [Track] {
        var remaining = byTempo
        var ordered: [Track] = []
        while !remaining.isEmpty {
            guard let current = ordered.last else {
                ordered.append(remaining.removeFirst())
                continue
            }
            let matches = remaining.indices.filter {
                remaining[$0].mixesInTempo(with: current.bpm) && keyStep(from: current, to: remaining[$0]) <= matchedStep
            }
            let next = matches.min { keyStep(from: current, to: remaining[$0]) < keyStep(from: current, to: remaining[$1]) } ?? 0
            ordered.append(remaining.remove(at: next))
        }
        return ordered
    }

    private static func keyStep(from a: Track, to b: Track) -> Int {
        guard let from = a.wheelPosition, let to = b.wheelPosition else { return unkeyedStep }
        guard from != to else { return 0 }
        let apart = abs(from / KeyNormalizer.wheelLetters - to / KeyNormalizer.wheelLetters)
        return 1 + min(apart, KeyNormalizer.wheelNumbers - apart)
    }
}
