/// An immutable snapshot of a document as UTF-16 code units.
///
/// Indexing an array is far faster than walking `String.Index` values.
public struct MarkdownText: Sendable, Equatable {
    public let units: [UInt16]

    public init(_ string: String) {
        units = Array(string.utf16)
    }

    public init(units: [UInt16]) {
        self.units = units
    }

    public var length: Int { units.count }

    public subscript(index: Int) -> UInt16 { units[index] }

    /// The unit at `index`, or `nil` when the index is out of bounds.
    public func unit(at index: Int) -> UInt16? {
        index >= 0 && index < units.count ? units[index] : nil
    }

    public func string(in range: MarkdownRange) -> String {
        String(decoding: units[range.location..<range.upperBound], as: UTF16.self)
    }

    /// Returns true when the text at `index` starts with `literal` (ASCII only).
    public func matches(_ literal: String, at index: Int) -> Bool {
        var position = index
        for unit in literal.utf16 {
            guard position < units.count, units[position] == unit else { return false }
            position += 1
        }
        return true
    }
}
