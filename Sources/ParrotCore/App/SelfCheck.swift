import Darwin
import Foundation

/// Once an hour, Parrot writes how much CPU it used over the hour (fork-023).
/// At rest it is near zero (0.05 % measured, 1.2 % while the mouse moved
/// before fork-023); a stream read in a loop once kept it at two full cores
/// for days, noticed only as a hot Mac (fork-008). Now a line says so within
/// the hour, in the log the doctor and the user's bug reports read.
@MainActor
final class SelfCheck {
    static let interval: TimeInterval = 60 * 60
    /// Above this share of one core over an hour, the line is a warning.
    static let warnAbove = 0.05

    private var timer: Timer?
    private var last = (cpu: SelfCheck.cpuSeconds(), at: Date())

    /// Lives as long as the app: the run loop keeps the timer, the timer
    /// keeps this.
    init() {
        timer = Timer.scheduledTimer(withTimeInterval: Self.interval, repeats: true) { _ in
            MainActor.assumeIsolated { self.check() }
        }
        timer?.tolerance = 60
    }

    private func check() {
        let now = (cpu: Self.cpuSeconds(), at: Date())
        let share = Self.share(cpu: now.cpu - last.cpu, over: now.at.timeIntervalSince(last.at))
        last = now
        let line = String(format: "health: %.2f %% of a core over the last hour", share * 100)
        if share > Self.warnAbove {
            Log.error("\(line) — more than \(Int(Self.warnAbove * 100)) %, something is spinning")
        } else {
            Log.info(line)
        }
    }

    /// The CPU used over `seconds` of wall time, as a share of one core.
    nonisolated static func share(cpu: TimeInterval, over seconds: TimeInterval) -> Double {
        seconds > 0 ? cpu / seconds : 0
    }

    /// User and system CPU time of this process so far.
    nonisolated static func cpuSeconds() -> TimeInterval {
        var usage = rusage()
        getrusage(RUSAGE_SELF, &usage)
        func seconds(_ t: timeval) -> TimeInterval { TimeInterval(t.tv_sec) + TimeInterval(t.tv_usec) / 1_000_000 }
        return seconds(usage.ru_utime) + seconds(usage.ru_stime)
    }
}
