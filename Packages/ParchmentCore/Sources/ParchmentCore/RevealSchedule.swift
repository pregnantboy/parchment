/// Timing for text Claude adds appearing as if typed: each inserted range is revealed from its start
/// at a steady pace, so a sentence types in instead of appearing all at once.
///
/// The text itself is in the document from the start; only its drawing is held back. So saving,
/// merging and the user's own typing never see half a change.
public struct RevealSchedule: Sendable, Equatable {
    public struct Reveal: Sendable, Equatable {
        public var range: MarkdownRange
        /// Seconds, on whatever clock the caller uses.
        public var start: Double
        public var duration: Double

        /// When the character at `offset` (counted from the range's start) appears.
        public func time(ofCharacterAt offset: Int) -> Double {
            guard range.length > 0 else { return start }
            return start + duration * Double(offset) / Double(range.length)
        }
    }

    /// Characters per second.
    public static let rate = 90.0
    /// A long change types in faster, so none takes longer than this.
    public static let maximumDuration = 1.2
    /// Changes longer than this appear at once (wet ink only): typing out a pasted chapter helps no one.
    public static let maximumLength = 5_000

    public private(set) var reveals: [Reveal] = []

    public init() {}

    public var isEmpty: Bool { reveals.isEmpty }

    public static func duration(forLength length: Int) -> Double {
        min(Double(length) / rate, maximumDuration)
    }

    /// Starts revealing `range` at `time`. Returns false (and adds nothing) for empty or very long ranges.
    @discardableResult
    public mutating func add(_ range: MarkdownRange, at time: Double) -> Bool {
        guard range.length > 0, range.length <= Self.maximumLength else { return false }
        reveals.append(Reveal(range: range, start: time, duration: Self.duration(forLength: range.length)))
        return true
    }

    /// How many characters of `reveal` show at `time`.
    public static func visibleCount(of reveal: Reveal, at time: Double) -> Int {
        guard reveal.duration > 0 else { return reveal.range.length }
        let fraction = (time - reveal.start) / reveal.duration
        if fraction <= 0 { return 0 }
        if fraction >= 1 { return reveal.range.length }
        return min(reveal.range.length, Int((Double(reveal.range.length) * fraction).rounded(.down)))
    }

    /// The characters still hidden at `time`, one range per unfinished reveal.
    public func hiddenRanges(at time: Double) -> [MarkdownRange] {
        reveals.compactMap { reveal in
            let visible = Self.visibleCount(of: reveal, at: time)
            guard visible < reveal.range.length else { return nil }
            return MarkdownRange(location: reveal.range.location + visible, length: reveal.range.length - visible)
        }
    }

    /// Where the typing has got to in the newest unfinished reveal, for a caret to sit at.
    public func typingPoint(at time: Double) -> Int? {
        guard let reveal = reveals.last(where: { Self.visibleCount(of: $0, at: time) < $0.range.length }) else { return nil }
        return reveal.range.location + Self.visibleCount(of: reveal, at: time)
    }

    /// Drops reveals finished more than `linger` seconds ago (time enough for their ink to dry) and
    /// returns their ranges.
    @discardableResult
    public mutating func prune(at time: Double, linger: Double = 0) -> [MarkdownRange] {
        var removed: [MarkdownRange] = []
        reveals.removeAll { reveal in
            let done = time >= reveal.start + reveal.duration + linger
            if done { removed.append(reveal.range) }
            return done
        }
        return removed
    }

    /// Shows at once every reveal that `range` touches: the user is typing there.
    public mutating func finish(touching range: MarkdownRange, at time: Double) {
        for index in reveals.indices where reveals[index].range.touches(range) {
            let reveal = reveals[index]
            if time < reveal.start + reveal.duration {
                reveals[index].start = time - reveal.duration
            }
        }
    }

    /// Shows everything at once.
    public mutating func finishAll(at time: Double) {
        for index in reveals.indices {
            reveals[index].start = min(reveals[index].start, time - reveals[index].duration)
        }
    }

    /// Moves every reveal through a later change. A reveal whose text is replaced entirely is dropped.
    public mutating func shift(by change: TextChange) {
        reveals = reveals.compactMap { reveal in
            var reveal = reveal
            let range = reveal.range
            if change.oldRange.upperBound <= range.location {
                reveal.range.location += change.newRange.length - change.oldRange.length
                return reveal
            }
            if change.oldRange.location >= range.upperBound { return reveal }
            let start = change.map(range.location)
            let end = change.map(range.upperBound)
            guard end > start else { return nil }
            reveal.range = MarkdownRange(location: start, length: end - start)
            return reveal
        }
    }
}
