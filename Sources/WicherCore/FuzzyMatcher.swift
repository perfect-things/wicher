import Foundation

/// Result of a fuzzy match: a score (higher is better) and the matched
/// character ranges within the candidate, for highlighting.
struct FuzzyResult {
    let score: Int
    let ranges: [NSRange]
}

/// Allocation-light fuzzy matcher for the window-title filter. Matches are
/// ranked in tiers, so a few typed letters find the title that contains them
/// together, early:
///
/// 1. the query is a prefix of the candidate,
/// 2. it occurs at the start of a word,
/// 3. it occurs anywhere (contiguously),
/// 4. its letters occur in order, scattered (subsequence).
///
/// Within a substring tier an earlier occurrence wins; within the scattered
/// tier contiguous runs and word-boundary hits score more. Candidate length
/// is only a tie-breaker. wicher does not try to clone any particular scoring
/// algorithm.
enum FuzzyMatcher {
    /// Score bands: each tier's scores stay inside its band.
    private static let tierBand = 1000

    /// Returns nil when `query` is not a subsequence of `candidate`.
    static func match(query: String, candidate: String) -> FuzzyResult? {
        if query.isEmpty { return FuzzyResult(score: 0, ranges: []) }
        let length = candidate.count
        // A small nudge towards shorter titles, never enough to cross a tier
        // or outweigh one character of position.
        let lengthBonus = max(0, 24 - length) / 5

        if let (range, tier) = substring(query, in: candidate) {
            let score = tier * tierBand - min(range.location, 99) * 5 + lengthBonus
            return FuzzyResult(score: score, ranges: [range])
        }
        guard let scattered = subsequence(query, in: candidate) else { return nil }
        return FuzzyResult(score: min(scattered.score, tierBand - 100) + lengthBonus,
                           ranges: scattered.ranges)
    }

    /// The best case-insensitive occurrence of `query` in `candidate` (a
    /// word-start one if any, else the first) and its tier: 3 at the start,
    /// 2 at a word start, 1 elsewhere. `NSString` search gives UTF-16 ranges
    /// directly, which is what highlighting needs.
    private static func substring(_ query: String, in candidate: String) -> (NSRange, Int)? {
        let s = candidate as NSString
        var search = NSRange(location: 0, length: s.length)
        var first: NSRange?
        while search.length > 0 {
            let found = s.range(of: query, options: .caseInsensitive, range: search)
            guard found.location != NSNotFound else { break }
            if found.location == 0 { return (found, 3) }
            if isWordStart(s, at: found.location) { return (found, 2) }
            if first == nil { first = found }
            let next = found.location + 1
            search = NSRange(location: next, length: s.length - next)
        }
        return first.map { ($0, 1) }
    }

    private static func isWordStart(_ s: NSString, at location: Int) -> Bool {
        guard location > 0 else { return true }
        let previous = s.rangeOfComposedCharacterSequence(at: location - 1)
        let ch = s.substring(with: previous)
        return !ch.unicodeScalars.contains { CharacterSet.alphanumerics.contains($0) }
    }

    /// Greedy in-order match of the query's characters, with bonuses for
    /// contiguous runs and word-boundary hits.
    private static func subsequence(_ query: String, in candidate: String) -> FuzzyResult? {
        // Lowercase per character and compare as strings: a character's
        // lowercase form is not always a single `Character` (e.g. "İ"), so
        // `Character(ch.lowercased())` can trap on an unusual window title.
        let qChars = query.map { $0.lowercased() }
        let cChars = Array(candidate)
        var qi = 0
        var score = 0
        var lastMatch = -2

        // Highlight ranges are built in the same pass, in UTF-16 offsets, so
        // they line up with NSAttributedString without re-walking the string.
        var ranges: [NSRange] = []
        var utf16Offset = 0

        for (ci, ch) in cChars.enumerated() {
            guard qi < qChars.count else { break }
            let width = ch.utf16.count
            defer { utf16Offset += width }
            guard ch.lowercased() == qChars[qi] else { continue }

            if ci == lastMatch + 1, let last = ranges.indices.last {
                score += 5
                ranges[last].length += width
            } else {
                score += 1
                ranges.append(NSRange(location: utf16Offset, length: width))
            }
            let prevIsSeparator = ci == 0 || !cChars[ci - 1].isLetter && !cChars[ci - 1].isNumber
            if prevIsSeparator { score += 3 }
            lastMatch = ci
            qi += 1
        }

        guard qi == qChars.count else { return nil }
        return FuzzyResult(score: score, ranges: ranges)
    }
}
