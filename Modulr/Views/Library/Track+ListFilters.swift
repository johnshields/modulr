import Foundation

/**
 * Track list filters
 * The predicates behind the track list's search box and its
 * Un-analysed and Unformatted toggles.
 */
extension Track {
    // Missing BPM or key.
    var isUnanalysed: Bool {
        bpm == nil || key == nil
    }

    // `query` arrives trimmed and lowercased. Title and artist match by
    // substring; key (raw or musical) and BPM only match exactly.
    func matches(_ query: String) -> Bool {
        if title.lowercased().contains(query) { return true }
        if let a = artist, a.lowercased().contains(query) { return true }
        if let k = key {
            if k.lowercased() == query { return true }
            if KeyNormalizer.toMusical(k).lowercased() == query { return true }
        }
        if let b = bpm, Formatters.bpm(b) == query { return true }
        return false
    }
}
