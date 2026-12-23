import Darwin
import Foundation

/// Samples the main thread's call stack from another thread. Diagnostic only.
nonisolated final class PadMainThreadSampler: @unchecked Sendable {
    struct Sample {
        let time: TimeInterval
        let frames: [UInt]
    }

    private static let depth = 80
    private static let capacity = 6_000
    private let thread: thread_t
    private let stackTop: UInt
    private let stackBottom: UInt
    // Allocated up front: the main thread may hold the malloc lock while it is suspended.
    private let addresses = UnsafeMutablePointer<UInt>.allocate(capacity: capacity * depth)
    private let counts = UnsafeMutablePointer<Int>.allocate(capacity: capacity)
    private let times = UnsafeMutablePointer<UInt64>.allocate(capacity: capacity)
    private var count = 0
    private var isRunning = false
    private let lock = NSLock()
    private let finished = DispatchSemaphore(value: 0)

    /// Must be created on the main thread.
    init() {
        thread = mach_thread_self()
        let top = UInt(bitPattern: pthread_get_stackaddr_np(pthread_self()))
        stackTop = top
        stackBottom = top - UInt(pthread_get_stacksize_np(pthread_self()))
    }

    func start() {
        lock.withLock { isRunning = true }
        count = 0
        var timebase = mach_timebase_info_data_t()
        mach_timebase_info(&timebase)
        let interval = 4_000_000 * UInt64(timebase.denom) / UInt64(timebase.numer)
        let sampling = Thread { [self] in
            Self.makeRealTime(period: interval)
            while lock.withLock({ isRunning }), count < Self.capacity {
                sample()
                // Strict: ordinary sleeps are coalesced and miss most frames.
                mach_wait_until(mach_absolute_time() + interval)
            }
            finished.signal()
        }
        sampling.qualityOfService = .userInteractive
        sampling.start()
    }

    func stop() -> [Sample] {
        lock.withLock { isRunning = false }
        finished.wait()
        return (0 ..< count).map { index in
            let start = addresses + index * Self.depth
            return Sample(
                time: TimeInterval(times[index]) / 1e9,
                frames: (0 ..< counts[index]).map { start[$0] }
            )
        }
    }

    /// Ordinary sleeps are coalesced, which misses most frames.
    private static func makeRealTime(period: UInt64) {
        var policy = thread_time_constraint_policy_data_t(
            period: UInt32(period), computation: UInt32(period / 20), constraint: UInt32(period / 4), preemptible: 1
        )
        let size = MemoryLayout<thread_time_constraint_policy_data_t>.size / MemoryLayout<integer_t>.size
        withUnsafeMutablePointer(to: &policy) {
            $0.withMemoryRebound(to: integer_t.self, capacity: size) {
                _ = thread_policy_set(
                    mach_thread_self(), thread_policy_flavor_t(THREAD_TIME_CONSTRAINT_POLICY), $0, mach_msg_type_number_t(size)
                )
            }
        }
    }

    private func sample() {
        var state = arm_thread_state64_t()
        var size = mach_msg_type_number_t(MemoryLayout<arm_thread_state64_t>.size / MemoryLayout<natural_t>.size)
        let output = addresses + count * Self.depth
        var length = 0
        guard thread_suspend(thread) == KERN_SUCCESS else { return }
        // Nothing until thread_resume may allocate or take a lock.
        let result = withUnsafeMutablePointer(to: &state) {
            $0.withMemoryRebound(to: natural_t.self, capacity: Int(size)) {
                thread_get_state(thread, thread_state_flavor_t(ARM_THREAD_STATE64), $0, &size)
            }
        }
        if result == KERN_SUCCESS {
            output[0] = UInt(state.__pc)
            length = 1
            var frame = UInt(state.__fp)
            while length < Self.depth, frame >= stackBottom, frame + 16 <= stackTop, frame % 8 == 0,
                  let pointer = UnsafePointer<UInt>(bitPattern: frame) {
                // Return addresses in system frames carry a pointer signature in their high bits.
                let address = pointer[1] & 0x0000_000F_FFFF_FFFF
                if address == 0 { break }
                output[length] = address
                length += 1
                if pointer[0] <= frame { break }
                frame = pointer[0]
            }
        }
        thread_resume(thread)
        guard length > 0 else { return }
        times[count] = clock_gettime_nsec_np(CLOCK_UPTIME_RAW)
        counts[count] = length
        count += 1
    }

    /// The function an address is in, with its image offset for symbolicating stripped code.
    static func name(_ address: UInt) -> String {
        var info = Dl_info()
        guard dladdr(UnsafeRawPointer(bitPattern: address), &info) != 0 else { return String(address, radix: 16) }
        let image = info.dli_fname.map { (String(cString: $0) as NSString).lastPathComponent } ?? "?"
        let offset = address - UInt(bitPattern: info.dli_fbase)
        return "\(image)+0x\(String(offset, radix: 16)) \(info.dli_sname.map { String(cString: $0) } ?? "?")"
    }
}
