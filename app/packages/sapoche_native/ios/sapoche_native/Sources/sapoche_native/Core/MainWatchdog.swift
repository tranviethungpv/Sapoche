import Foundation
import Dispatch

/// Watches the main queue while the app is on screen: dispatches a ping every [intervalMs] and, if the main thread has not
/// answered within [thresholdMs], writes one `main` warning to [EventLog] (at most once every [cooldownMs]) using the same
/// wording as Android's `MainWatchdog.kt`. Paused in the background so it never wakes the phone, and skips the first tick after
/// returning to the front.
final class MainWatchdog: @unchecked Sendable {
    private let cond = NSCondition()
    private var visible = false
    private var skipNext = false
    private var stopped = false
    private var running = false
    private var lastReportMs: Int64?
    private var hint: String?

    private let postMain: (@escaping @Sendable () -> Void) -> Void
    private let nowMs: () -> Int64
    private let report: (String) -> Void
    private let intervalMs: Int64
    private let thresholdMs: Int64
    private let cooldownMs: Int64
    private let maxWaitMs: Int64

    /// What the bridge is currently doing on `@MainActor`, if anything, so a hang names the command.
    var activeHint: String? {
        get {
            cond.lock()
            defer { cond.unlock() }
            return hint
        }
        set {
            cond.lock()
            hint = newValue
            cond.unlock()
        }
    }

    init(
        postMain: @escaping (@escaping @Sendable () -> Void) -> Void = { block in DispatchQueue.main.async(execute: block) },
        nowMs: @escaping () -> Int64 = { Int64(ProcessInfo.processInfo.systemUptime * 1000) },
        report: @escaping (String) -> Void = { EventLog.w("main", $0) },
        intervalMs: Int64 = 1_000,
        thresholdMs: Int64 = 200,
        cooldownMs: Int64 = 10_000,
        maxWaitMs: Int64 = 5_000
    ) {
        self.postMain = postMain
        self.nowMs = nowMs
        self.report = report
        self.intervalMs = intervalMs
        self.thresholdMs = thresholdMs
        self.cooldownMs = cooldownMs
        self.maxWaitMs = maxWaitMs
    }

    func setVisible(_ on: Bool) {
        cond.lock()
        let changed = visible != on
        visible = on
        if on && changed {
            skipNext = true
            startLoopLocked()
        }
        if changed { cond.broadcast() }
        cond.unlock()
    }

    func stop() {
        cond.lock()
        stopped = true
        visible = false
        cond.broadcast()
        cond.unlock()
    }

    private func startLoopLocked() {
        guard !running else { return }
        running = true
        let queue = DispatchQueue(label: "app.sapoche.watchdog", qos: .utility)
        queue.async { [weak self] in self?.loop() }
    }

    private func loop() {
        while true {
            cond.lock()
            while !visible && !stopped {
                cond.wait()
            }
            if stopped {
                cond.unlock()
                return
            }
            _ = cond.wait(until: Date(timeIntervalSinceNow: Double(intervalMs) / 1000.0))
            if stopped {
                cond.unlock()
                return
            }
            guard visible else {
                cond.unlock()
                continue
            }
            let shouldSkip = skipNext
            skipNext = false
            cond.unlock()
            if shouldSkip { continue }
            probeOnce(requireVisible: true)
        }
    }

    /// Sends one ping to the main queue and logs if it was held longer than [thresholdMs].
    func probeOnce(requireVisible: Bool = false) {
        let answered = DispatchSemaphore(value: 0)
        let started = nowMs()
        postMain { answered.signal() }
        if answered.wait(timeout: .now() + .milliseconds(Int(thresholdMs))) == .success { return }
        let detail = activeHint ?? "main"
        let extra = max(0, maxWaitMs - thresholdMs)
        if extra > 0 {
            _ = answered.wait(timeout: .now() + .milliseconds(Int(extra)))
        }
        let ended = nowMs()
        let held = max(thresholdMs, ended - started)
        cond.lock()
        let allow = (!requireVisible || visible) && (lastReportMs == nil || ended - lastReportMs! >= cooldownMs)
        if allow { lastReportMs = ended }
        cond.unlock()
        if allow {
            report("the main thread was held for \(held)ms: \(detail)")
        }
    }
}
