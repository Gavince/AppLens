import Foundation

@main
struct LiveSamplingTests {
    static func main() {
        let first = HostTicks(ticks: [0, 0, 0, 0])
        precondition(first.utilization(since: first) == nil)
        precondition(HostTicks(ticks: [10, 20, 70, 0]).utilization(since: first).map { abs($0 - 0.30) < 0.00001 } == true)
        let wrap = HostTicks(ticks: [.max, 0, 0, 0])
        precondition(first.utilization(since: wrap) == 1)
        precondition(liveBytes(16 * 1_073_741_824) == "16.00 GiB")
        let sample = SystemMonitor.sampleRaw()
        precondition(sample.2.contains { $0.pid == getpid() && $0.rss > 0 })
        print("LiveSamplingTests passed")
    }
}
