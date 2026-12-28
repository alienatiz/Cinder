import CinderCore
import CinderDSP
import Darwin

/// malloc-owned storage transferable to the C renderer without a second PCM cache.
final class PreparedSamples: RandomAccessCollection {
    typealias Index = Int
    typealias Element = Float
    let pointer: UnsafeMutablePointer<Float>
    let capacity: Int
    private(set) var count = 0
    var startIndex: Int { 0 }
    var endIndex: Int { count }
    func index(after index: Int) -> Int { index + 1 }
    func index(before index: Int) -> Int { index - 1 }
    func index(_ index: Int, offsetBy distance: Int) -> Int { index + distance }
    func distance(from start: Int, to end: Int) -> Int { end - start }
    private var ownsMemory = true
    init(capacity: Int) throws {
        guard (0...32_000_000).contains(capacity) else { throw CinderError.audio("Music buffers exceed 256 MB.") }
        guard let memory = calloc(Swift.max(1, capacity), MemoryLayout<Float>.size) else { throw CinderError.audio("Cannot allocate music conversion buffers.") }
        pointer = memory.assumingMemoryBound(to: Float.self); self.capacity = capacity
    }
    subscript(index: Int) -> Float {
        get { pointer[index] }
        set { pointer[index] = newValue }
    }
    func append(_ value: Float) { precondition(count < capacity); pointer[count] = value; count += 1 }
    func transferOwnership() { ownsMemory = false }
    deinit { if ownsMemory { free(pointer) } }
}

enum MusicLoader {
    /// One downward trim per track preserves the stereo image and dynamics.
    static func matchLevel(_ left: PreparedSamples, _ right: PreparedSamples, from start: Int = 0) throws {
        let end = left.count
        guard end > start else { return }
        var energy = 0.0
        for i in start..<end {
            if i % 4096 == 0 { try Task.checkCancellation() }
            let l = Double(left[i]), r = Double(right[i])
            energy += l*l + r*r
        }
        let rms = sqrt(energy / (2 * Double(end - start)))
        guard rms > CINDER_SIGNAL_RMS else { return }
        let trim = Float(CINDER_SIGNAL_RMS / rms)
        for i in start..<end {
            if i % 4096 == 0 { try Task.checkCancellation() }
            left[i] *= trim
            right[i] *= trim
        }
    }
}
