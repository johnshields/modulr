/**
 * Track+ListFilters
 * Filters track rows by library metadata and analysis state.
 */

import Foundation

extension Track {
    var isUnanalyzed: Bool {
        bpm == nil || key == nil
    }

    var needsGenre: Bool {
        (genre ?? "").isEmpty
    }

    func matches(_ query: String) -> Bool {
        if title.lowercased().contains(query) { return true }
        if let a = artist, a.lowercased().contains(query) { return true }
        if let g = genre, g.lowercased().contains(query) { return true }
        if let k = key {
            if k.lowercased() == query { return true }
            if KeyNormalizer.toMusical(k).lowercased() == query { return true }
        }
        if let b = bpm, Formatters.bpm(b) == query { return true }
        return false
    }
}

enum TrackFilter: CaseIterable {
    case unanalyzed, unformatted, noGenre

    var title: String {
        switch self {
        case .unanalyzed: return "Un-analyzed"
        case .unformatted: return "Unformatted"
        case .noGenre: return "No Genre"
        }
    }

    var systemImage: String {
        switch self {
        case .unanalyzed: return "waveform.badge.exclamationmark"
        case .unformatted: return "textformat.abc"
        case .noGenre: return "tag.slash"
        }
    }

    var help: String {
        switch self {
        case .unanalyzed: return "Show only tracks missing BPM or key"
        case .unformatted: return "Show only tracks not in DJ format"
        case .noGenre: return "Show only tracks without a genre"
        }
    }

    func matches(_ track: Track) -> Bool {
        switch self {
        case .unanalyzed: return track.isUnanalyzed
        case .unformatted: return !track.isDJFormatted
        case .noGenre: return track.needsGenre
        }
    }
}
