import Foundation

// Constant-velocity Kalman filter for each independent box coordinate.
private struct Axis {
    var position: CGFloat
    var velocity: CGFloat = 0
    var variance: CGFloat = 4
    var covariance: CGFloat = 0
    var velocityVariance: CGFloat = 25

    mutating func predict(_ dt: CGFloat) {
        position += velocity * dt
        variance += 2 * dt * covariance + dt * dt * velocityVariance + dt
        covariance += dt * velocityVariance
        velocityVariance += dt * 0.1
    }

    mutating func correct(_ measurement: CGFloat) {
        let residual = measurement - position
        let gain = variance / (variance + 1)
        let velocityGain = covariance / (variance + 1)
        position += gain * residual
        velocity += velocityGain * residual
        velocityVariance -= velocityGain * covariance
        covariance *= 1 - gain
        variance *= 1 - gain
    }
}

private final class Track {
    let id: Int
    let category: Int
    var lastSeen: Double
    var visible = true
    var history: [CGPoint] = []
    private var x, y, width, height: Axis

    init(_ box: Box, id: Int, time: Double) {
        self.id = id
        category = box.category
        lastSeen = time
        x = Axis(position: box.rect.midX)
        y = Axis(position: box.rect.midY)
        width = Axis(position: box.rect.width)
        height = Axis(position: box.rect.height)
    }

    var rect: CGRect {
        let w = max(1, width.position)
        let h = max(1, height.position)
        return CGRect(x: x.position - w / 2, y: y.position - h / 2, width: w, height: h)
    }

    func predict(_ dt: CGFloat) {
        x.predict(dt)
        y.predict(dt)
        if !visible {
            width.velocity = 0
            height.velocity = 0
        }
        width.predict(dt)
        height.predict(dt)
    }

    func observe(_ box: Box, time: Double) -> Box {
        x.correct(box.rect.midX)
        y.correct(box.rect.midY)
        width.correct(box.rect.width)
        height.correct(box.rect.height)
        visible = true
        lastSeen = time
        history.append(CGPoint(x: x.position, y: y.position))
        if history.count > 30 { history.removeFirst() }
        var result = box
        result.rect = rect
        result.trackID = id
        result.trail = history
        return result
    }
}

final class ByteTracker {
    private var tracks: [Track] = []
    private var nextID = 1
    private var previousTime: Double?

    func update(_ boxes: [Box], threshold: Float, time: Double) -> [Box] {
        let elapsed = time - (previousTime ?? time)
        previousTime = time
        tracks.removeAll { time - $0.lastSeen > 0.65 || elapsed < 0 }
        for track in tracks { track.predict(CGFloat(elapsed * 30)) }
        let strong = boxes.filter { $0.score > threshold }
        let weakBoxes = boxes.filter { $0.score <= threshold }
        var output: [Box] = []
        var used = Set<Int>()
        let active = tracks.filter { $0.visible }
        for track in tracks { track.visible = false }

        // First recover active or recently lost tracks with confident observations.
        for (track, index) in associate(tracks, strong, minimum: 0.2) {
            output.append(track.observe(strong[index], time: time))
            used.insert(index)
        }
        // Weak detections may sustain active tracks only, never start a new ID.
        for (track, index) in associate(active.filter { !$0.visible }, weakBoxes, minimum: 0.5) {
            output.append(track.observe(weakBoxes[index], time: time))
        }
        for (index, box) in strong.enumerated() where !used.contains(index) {
            let track = Track(box, id: nextID, time: time)
            nextID += 1
            tracks.append(track)
            output.append(track.observe(box, time: time))
        }
        return output
    }

    private func associate(_ pool: [Track], _ boxes: [Box], minimum: Double) -> [(Track, Int)] {
        guard !pool.isEmpty, !boxes.isEmpty else { return [] }
        var matches: [(Track, Int)] = []
        let groups = Dictionary(grouping: pool, by: { $0.category })
        for (category, indices) in Dictionary(grouping: boxes.indices, by: { boxes[$0].category }) {
            guard let candidates = groups[category] else { continue }
            let costs = indices.map { index -> [Double] in
                let box = boxes[index].rect
                return candidates.map { candidate in
                    let rect = candidate.rect
                    let overlap = rect.intersection(box)
                    guard !overlap.isEmpty else { return 2.0 }
                    let area = overlap.width * overlap.height
                    let union = rect.width * rect.height + box.width * box.height - area
                    let iou = Double(area / union)
                    return iou >= minimum ? 1 - iou : 2.0
                }
            }
            for (row, column) in assignment(costs) {
                matches.append((candidates[column], indices[row]))
            }
        }
        return matches
    }

    // Rectangular Hungarian assignment. Each observation also has an unmatched option.
    private func assignment(_ costs: [[Double]]) -> [(Int, Int)] {
        let rows = costs.count
        let real = costs[0].count
        let columns = real + rows
        var u = Array(repeating: 0.0, count: rows + 1)
        var v = Array(repeating: 0.0, count: columns + 1)
        var owner = Array(repeating: 0, count: columns + 1)
        var parent = owner
        for row in 1...rows {
            owner[0] = row
            var j = 0
            var slack = Array(repeating: Double.infinity, count: columns + 1)
            var seen = Array(repeating: false, count: columns + 1)
            repeat {
                seen[j] = true
                let i = owner[j]
                var delta = Double.infinity
                var next = 0
                for k in 1...columns where !seen[k] {
                    let cost = k <= real ? costs[i - 1][k - 1] : 1.0
                    let reduced = cost - u[i] - v[k]
                    if reduced < slack[k] {
                        slack[k] = reduced
                        parent[k] = j
                    }
                    if slack[k] < delta {
                        delta = slack[k]
                        next = k
                    }
                }
                for k in 0...columns {
                    if seen[k] {
                        u[owner[k]] += delta
                        v[k] -= delta
                    } else {
                        slack[k] -= delta
                    }
                }
                j = next
            } while owner[j] != 0
            repeat {
                let previous = parent[j]
                owner[j] = owner[previous]
                j = previous
            } while j != 0
        }
        return (1...real).compactMap { owner[$0] == 0 ? nil : (owner[$0] - 1, $0 - 1) }
    }
}
