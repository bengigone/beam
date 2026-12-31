import Foundation

public enum FuzzyMatcher {
    public static func score(query: String, candidate: String) -> Int? {
        let trimmed = query.trimmingCharacters(in: .whitespacesAndNewlines)
        if trimmed.isEmpty { return 0 }

        let q = Array(trimmed.lowercased())
        let c = Array(candidate.lowercased())
        if q.count > c.count { return nil }

        // Direct substring matches rank cleanly ahead of scattered subsequence matches.
        if let range = candidate.lowercased().range(of: trimmed.lowercased()) {
            let offset = candidate.lowercased().distance(from: candidate.lowercased().startIndex, to: range.lowerBound)
            let isBoundary = offset == 0 || isWordBoundary(c[offset - 1])
            return 10_000 + (isBoundary ? 500 : 0) - offset * 5 - (c.count - q.count)
        }

        // Token-wise matching ("t3 billing" matches "Billing Redesign · T3 Code").
        let tokens = trimmed.lowercased().split(whereSeparator: { $0.isWhitespace })
        if tokens.count > 1 {
            var total = 0
            for token in tokens {
                guard let part = score(query: String(token), candidate: candidate) else {
                    return nil
                }
                total += part
            }
            return total
        }

        var qi = 0
        var totalScore = 0
        var consecutive = 0
        var firstMatchIndex = -1

        for ci in 0..<c.count {
            if qi < q.count && c[ci] == q[qi] {
                if firstMatchIndex == -1 { firstMatchIndex = ci }
                consecutive += 1
                totalScore += 10 + consecutive * 8
                if ci == 0 || isWordBoundary(c[ci - 1]) {
                    totalScore += 25
                }
                qi += 1
            } else {
                consecutive = 0
            }
        }

        guard qi == q.count else { return nil }
        return totalScore - max(0, firstMatchIndex) - (c.count - q.count)
    }

    public static func filter<T>(_ items: [T], query: String, text: (T) -> String) -> [T] {
        let trimmed = query.trimmingCharacters(in: .whitespacesAndNewlines)
        if trimmed.isEmpty { return items }

        let scored: [(item: T, score: Int, index: Int)] = items.enumerated().compactMap { index, item in
            guard let s = score(query: trimmed, candidate: text(item)) else { return nil }
            return (item, s, index)
        }

        return scored
            .sorted { lhs, rhs in
                if lhs.score != rhs.score { return lhs.score > rhs.score }
                return lhs.index < rhs.index
            }
            .map(\.item)
    }

    private static func isWordBoundary(_ ch: Character) -> Bool {
        ch == " " || ch == "-" || ch == "_" || ch == "/" || ch == "." || ch == ":" || ch == "·"
    }
}
