import Foundation
import Synchronization

/// S03: True lock-free Single-Producer Single-Consumer (SPSC) stereo Float32 PCM ring buffer.
/// - Fixed pre-allocated memory (~1.0 MiB at 131,072 frames, flat regardless of track length!).
/// - Producer (`StreamingDecoder`) calls `write(...)` on its background queue.
/// - Consumer (`AVAudioSourceNode` render thread) calls `read(...)` with ZERO locks and ZERO allocations.
final class PCMBufferQueue: @unchecked Sendable {
    let capacity: Int
    private let mask: Int
    private let leftStorage: UnsafeMutablePointer<Float>
    private let rightStorage: UnsafeMutablePointer<Float>
    private let writeIndex = Atomic<Int>(0)
    private let readIndex = Atomic<Int>(0)
    let eofFlag = Atomic<Bool>(false)
    let decodeErrorFlag = Atomic<Bool>(false)

    /// `capacityPowerOfTwo`: e.g. 17 -> 131,072 stereo frames (~2.73s @ 48 kHz = 1.0 MiB total).
    init(capacityPowerOfTwo: Int = 17) {
        let cap = 1 << capacityPowerOfTwo
        self.capacity = cap
        self.mask = cap - 1
        self.leftStorage = .allocate(capacity: cap)
        self.rightStorage = .allocate(capacity: cap)
        self.leftStorage.initialize(repeating: 0, count: cap)
        self.rightStorage.initialize(repeating: 0, count: cap)
    }

    deinit {
        leftStorage.deallocate()
        rightStorage.deallocate()
    }

    var availableToRead: Int {
        let w = writeIndex.load(ordering: .acquiring)
        let r = readIndex.load(ordering: .relaxed)
        return max(0, w - r)
    }

    var availableToWrite: Int {
        let w = writeIndex.load(ordering: .relaxed)
        let r = readIndex.load(ordering: .acquiring)
        return max(0, capacity - (w - r))
    }

    /// Resets indices when consumer is paused/stopped.
    func reset() {
        eofFlag.store(false, ordering: .releasing)
        decodeErrorFlag.store(false, ordering: .releasing)
        readIndex.store(0, ordering: .releasing)
        writeIndex.store(0, ordering: .releasing)
    }

    /// Producer-only write (background decoder thread). Returns frames written.
    @discardableResult
    func write(left: UnsafePointer<Float>, right: UnsafePointer<Float>, count: Int) -> Int {
        let w = writeIndex.load(ordering: .relaxed)
        let r = readIndex.load(ordering: .acquiring)
        let free = capacity - (w - r)
        let toWrite = min(count, max(0, free))
        guard toWrite > 0 else { return 0 }

        let start = w & mask
        let firstPart = min(toWrite, capacity - start)
        memcpy(leftStorage + start, left, firstPart * MemoryLayout<Float>.size)
        memcpy(rightStorage + start, right, firstPart * MemoryLayout<Float>.size)

        let secondPart = toWrite - firstPart
        if secondPart > 0 {
            memcpy(leftStorage, left + firstPart, secondPart * MemoryLayout<Float>.size)
            memcpy(rightStorage, right + firstPart, secondPart * MemoryLayout<Float>.size)
        }

        writeIndex.store(w + toWrite, ordering: .releasing)
        return toWrite
    }

    /// Consumer-only read (real-time CoreAudio IOThread). ZERO locks, ZERO allocations.
    @discardableResult
    func read(outLeft: UnsafeMutablePointer<Float>, outRight: UnsafeMutablePointer<Float>, count: Int) -> Int {
        let r = readIndex.load(ordering: .relaxed)
        let w = writeIndex.load(ordering: .acquiring)
        let avail = w - r
        let toRead = min(count, max(0, avail))
        guard toRead > 0 else { return 0 }

        let start = r & mask
        let firstPart = min(toRead, capacity - start)
        memcpy(outLeft, leftStorage + start, firstPart * MemoryLayout<Float>.size)
        memcpy(outRight, rightStorage + start, firstPart * MemoryLayout<Float>.size)

        let secondPart = toRead - firstPart
        if secondPart > 0 {
            memcpy(outLeft + firstPart, leftStorage, secondPart * MemoryLayout<Float>.size)
            memcpy(outRight + firstPart, rightStorage, secondPart * MemoryLayout<Float>.size)
        }

        readIndex.store(r + toRead, ordering: .releasing)
        return toRead
    }
}
