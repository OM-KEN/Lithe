import Foundation

struct CompressionProgress: Equatable {
    var cycleID: UUID?
    var total = 0
    var completed = 0
    var failed = 0
    var isProcessing = false

    var fraction: Double { total > 0 ? Double(completed) / Double(total) : 0 }
    var isFinished: Bool { total > 0 && completed == total && !isProcessing }
}

/// Presentation time is independent of compression. A completed job never waits for this clock.
struct CompressionAnimationTimeline {
    static let openingDuration = 0.6
    static let diffusionDuration = 0.775
    private(set) var startTime: TimeInterval
    private(set) var head = -32.0 / 360
    private(set) var velocity = 0.0
    private(set) var finishStart: TimeInterval?
    private(set) var arrivalTime: TimeInterval?
    private var lastTime: TimeInterval
    private var target = 0.0
    private var completionTime: TimeInterval?
    private var finishHead = 0.0
    private var finishVelocity = 0.0
    private var finishDuration = 0.48

    init(startTime: TimeInterval) {
        self.startTime = startTime
        lastTime = startTime
    }

    mutating func update(_ progress: CompressionProgress, at time: TimeInterval) {
        advance(to: time)
        target = max(target, min(1, progress.fraction))
        if progress.isFinished && completionTime == nil { completionTime = time }
        // A newly appended batch can resume a cycle that has not reached its ending yet.
        if !progress.isFinished && finishStart == nil { completionTime = nil }
        advance(to: time)
    }

    mutating func advance(to time: TimeInterval) {
        let time = max(lastTime, time)
        let elapsed = time - startTime
        let openingEnd = startTime + Self.openingDuration
        if elapsed <= Self.openingDuration {
            let u = min(1, elapsed / Self.openingDuration)
            let a = -32.0 / 360, b = 131.0 / 360
            let m0 = 0.72, m1 = 0.12
            head = (2*u*u*u - 3*u*u + 1)*a + (u*u*u - 2*u*u + u)*m0
                + (-2*u*u*u + 3*u*u)*b + (u*u*u - u*u)*m1
            velocity = ((6*u*u - 6*u)*a + (3*u*u - 4*u + 1)*m0
                + (-6*u*u + 6*u)*b + (3*u*u - 2*u)*m1) / Self.openingDuration
        } else if finishStart == nil {
            if lastTime < openingEnd { head = 131.0 / 360; velocity = 0.2 }
            if completionTime == nil {
                let dt = min(0.1, time - max(lastTime, openingEnd))
                let destination = 131.0 / 360 + target * 0.50
                // Critically damped travel: a stalled job holds its position while the fibers move.
                let offset = head - destination, omega = 7.0
                let decay = exp(-omega * dt), blend = velocity + omega * offset
                let next = destination + (offset + blend * dt) * decay
                velocity = max(0, (velocity - omega * blend * dt) * decay)
                head = max(head, next)
            }
        }
        if let completionTime, elapsed >= Self.openingDuration, finishStart == nil {
            let start = max(openingEnd, completionTime)
            finishStart = start
            finishHead = head
            finishVelocity = max(0, velocity)
            let distance = max(0.001, 354.0 / 360 - head)
            finishDuration = min(0.48, distance / max(0.001, finishVelocity) * 0.8)
            arrivalTime = start + finishDuration
        }
        if let finishStart {
            let dt = min(finishDuration, max(0, time - finishStart))
            let acceleration = 2 * (354.0 / 360 - finishHead - finishVelocity * finishDuration)
                / (finishDuration * finishDuration)
            head = min(354.0 / 360, finishHead + finishVelocity * dt + acceleration * dt * dt / 2)
            velocity = max(0, finishVelocity + acceleration * dt)
        }
        lastTime = time
    }

    func finishFraction(at time: TimeInterval) -> Double {
        guard let finishStart else { return 0 }
        return min(1, max(0, (time - finishStart) / finishDuration))
    }

    func diffusionTime(at time: TimeInterval) -> Double {
        guard let arrivalTime else { return 0 }
        return max(0, time - arrivalTime)
    }

    func hasArrived(at time: TimeInterval) -> Bool {
        arrivalTime.map { time >= $0 } ?? false
    }

    func endingIsComplete(at time: TimeInterval) -> Bool {
        arrivalTime.map { time >= $0 + Self.diffusionDuration } ?? false
    }
}
