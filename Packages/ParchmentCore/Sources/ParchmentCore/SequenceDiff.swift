/// The smallest set of changed runs between two sequences, found with Myers' algorithm.
///
/// Used line by line: each line is turned into an integer first, so comparing is cheap.
public enum SequenceDiff {
    /// A run of `a[a]` replaced by `b[b]`. Either range may be empty (an insertion or a deletion).
    public struct Hunk: Hashable, Sendable {
        public var a: Range<Int>
        public var b: Range<Int>

        public init(a: Range<Int>, b: Range<Int>) {
            self.a = a
            self.b = b
        }
    }

    /// Past this many edits the middle of the two sequences is reported as one hunk, which keeps
    /// time and memory bounded for unrelated texts.
    public static let defaultEditLimit = 2_000

    /// The changed runs between `a` and `b`, in order, never touching each other.
    public static func hunks<Element: Equatable>(
        _ a: [Element],
        _ b: [Element],
        editLimit: Int = defaultEditLimit
    ) -> [Hunk] {
        var prefix = 0
        let shared = min(a.count, b.count)
        while prefix < shared, a[prefix] == b[prefix] {
            prefix += 1
        }
        var suffix = 0
        while suffix < shared - prefix, a[a.count - 1 - suffix] == b[b.count - 1 - suffix] {
            suffix += 1
        }
        let coreA = Array(a[prefix..<(a.count - suffix)])
        let coreB = Array(b[prefix..<(b.count - suffix)])
        let n = coreA.count
        let m = coreB.count
        if n == 0, m == 0 { return [] }
        let whole = [Hunk(a: prefix..<(prefix + n), b: prefix..<(prefix + m))]
        if n == 0 || m == 0 { return whole }

        guard let matches = matchedPairs(coreA, coreB, editLimit: editLimit) else { return whole }

        var hunks: [Hunk] = []
        var nextA = 0
        var nextB = 0
        for (i, j) in matches {
            if i > nextA || j > nextB {
                hunks.append(Hunk(a: (prefix + nextA)..<(prefix + i), b: (prefix + nextB)..<(prefix + j)))
            }
            nextA = i + 1
            nextB = j + 1
        }
        if nextA < n || nextB < m {
            hunks.append(Hunk(a: (prefix + nextA)..<(prefix + n), b: (prefix + nextB)..<(prefix + m)))
        }
        return hunks
    }

    /// Index pairs of equal elements on a shortest edit path, ascending, or `nil` past the limit.
    private static func matchedPairs<Element: Equatable>(
        _ a: [Element],
        _ b: [Element],
        editLimit: Int
    ) -> [(Int, Int)]? {
        let n = a.count
        let m = b.count
        let maxD = n + m
        let offset = maxD + 1
        var v = [Int](repeating: 0, count: 2 * maxD + 3)
        // trace[d] holds v for k in -(d+1)...(d+1) as it was before step d.
        var trace: [[Int]] = []
        var finalD: Int?

        search: for d in 0...min(maxD, editLimit) {
            trace.append(Array(v[(offset - d - 1)...(offset + d + 1)]))
            for k in stride(from: -d, through: d, by: 2) {
                var x: Int
                if k == -d || (k != d && v[offset + k - 1] < v[offset + k + 1]) {
                    x = v[offset + k + 1]
                } else {
                    x = v[offset + k - 1] + 1
                }
                var y = x - k
                while x < n, y < m, a[x] == b[y] {
                    x += 1
                    y += 1
                }
                v[offset + k] = x
                if x >= n, y >= m {
                    finalD = d
                    break search
                }
            }
        }
        guard let finalD else { return nil }

        var pairs: [(Int, Int)] = []
        var x = n
        var y = m
        for d in stride(from: finalD, through: 1, by: -1) {
            let saved = trace[d]
            func previous(_ k: Int) -> Int { saved[k + d + 1] }
            let k = x - y
            let previousK = (k == -d || (k != d && previous(k - 1) < previous(k + 1))) ? k + 1 : k - 1
            let previousX = previous(previousK)
            let previousY = previousX - previousK
            let snakeX = previousK == k + 1 ? previousX : previousX + 1
            let snakeY = snakeX - k
            var sx = x
            var sy = y
            while sx > snakeX, sy > snakeY {
                sx -= 1
                sy -= 1
                pairs.append((sx, sy))
            }
            x = previousX
            y = previousY
        }
        while x > 0, y > 0 {
            x -= 1
            y -= 1
            pairs.append((x, y))
        }
        return pairs.reversed()
    }
}
