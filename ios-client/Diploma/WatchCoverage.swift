import Foundation

struct WatchCoverage {
    let duration: Double
    private var previous: (position: Double, time: TimeInterval)?
    private var ranges: [Range<Double>] = []

    var watchedSeconds: Int {
        Int(ranges.reduce(0) { $0 + $1.upperBound - $1.lowerBound }.rounded(.down))
    }

    mutating func interrupt() {
        previous = nil
    }

    mutating func sample(position: Double, time: TimeInterval, rate: Double) {
        guard position.isFinite, rate > 0 else {
            interrupt()
            return
        }

        let position = min(max(position, 0), duration)
        defer { previous = (position, time) }
        guard let previous else { return }
        let advance = position - previous.position
        let elapsed = time - previous.time
        // A scrubber jump or a stalled observer can move the playhead without playing the interval.
        guard elapsed > 0, elapsed <= 1, advance > 0, advance <= elapsed * rate + 0.10 else { return }
        insert(previous.position..<position)
    }

    private mutating func insert(_ range: Range<Double>) {
        var merged = range
        var result: [Range<Double>] = []
        for existing in ranges {
            if existing.upperBound < merged.lowerBound || merged.upperBound < existing.lowerBound {
                result.append(existing)
            } else {
                merged = min(merged.lowerBound, existing.lowerBound)..<max(merged.upperBound, existing.upperBound)
            }
        }
        result.append(merged)
        ranges = result
    }
}
