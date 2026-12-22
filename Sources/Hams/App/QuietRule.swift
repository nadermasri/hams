import Foundation

/// Decides when a recording was probably forgotten: hardly any words for a while.
/// It counts words instead of waiting for total silence, because a forgotten recording still
/// catches a stray word now and then (a cough, a door, someone passing by).
enum QuietRule {
    /// Fewer words per minute than this isn't a conversation.
    static let wordsPerMinute = 2.0
    /// This many words while Hams is asking means people are talking again.
    static let wordsToContinue = 8
    /// How long Hams waits for an answer before it stops.
    static let secondsToAnswer = 60.0

    static func words(in segments: [Segment], after time: TimeInterval) -> Int {
        segments.reversed().prefix { $0.time > time }
            .reduce(0) { $0 + $1.text.split(whereSeparator: \.isWhitespace).count }
    }

    /// `since`: when the recording started, or the last time you showed you were still there.
    static func isQuiet(_ segments: [Segment], now: TimeInterval, since: TimeInterval, minutes: Int) -> Bool {
        let window = Double(minutes) * 60
        guard minutes > 0, now - since >= window else { return false }
        return Double(words(in: segments, after: now - window)) < wordsPerMinute * Double(minutes)
    }
}
