import Foundation

// Keep pumping the main queue while the real monitor polls on its probe queues.
private func waitForSnapshot(_ message: String, until ready: () -> Bool) {
    let deadline = Date().addingTimeInterval(5)
    while !ready() && Date() < deadline {
        RunLoop.main.run(until: Date().addingTimeInterval(0.01))
    }
    check(ready(), message)
}

private final class AgentTestStates {
    private let lock = NSLock()
    private var values: [AgentKind: AgentActivity] = [:]

    func set(_ kind: AgentKind, _ state: AgentActivity) {
        lock.lock()
        defer { lock.unlock() }
        values[kind] = state
    }

    func sample(_ kind: AgentKind) -> AgentActivity {
        lock.lock()
        defer { lock.unlock() }
        return values[kind] ?? .idle
    }
}

func checkAgentMonitor() {
    let states = AgentTestStates()
    states.set(.codex, .active)
    let probes = AgentKind.allCases.map { kind in
        AgentActivityMonitor.Probe(kind, every: 0.03) { states.sample(kind) }
    }
    let monitor = AgentActivityMonitor(probes: probes)
    let power = PowerManager()
    defer { monitor.stop(); power.disable() }
    var latest = AgentSnapshot()
    var unexpectedlyIdle = false
    var mustStayAwake = true
    check(latest.needsPower, "Auto waits for initial readings from every configured agent")
    monitor.start { snapshot in
        precondition(Thread.isMainThread, "Deliver activity changes on the main queue")
        latest = snapshot
        if snapshot.needsPower {
            do { try power.enable() }
            catch { fatalError("Failed to create test power assertions: \(error)") }
        } else {
            if mustStayAwake { unexpectedlyIdle = true }
            power.disable()
        }
    }
    waitForSnapshot("All probes report while Codex is running") {
        latest.states.count == AgentKind.allCases.count && latest.states[.codex] == .active
    }
    check(ownedWorkAssertions().count == 2, "A running agent holds system and display assertions")

    states.set(.workBuddy, .active)
    waitForSnapshot("A second agent starts before the first finishes") { latest.states[.workBuddy] == .active }
    states.set(.codex, .idle)
    waitForSnapshot("Finishing Codex leaves WorkBuddy active") { latest.states[.codex] == .idle }
    check(ownedWorkAssertions().count == 2, "Both assertions survive the handoff between agents")

    states.set(.claude, .active)
    waitForSnapshot("Claude starts working") { latest.states[.claude] == .active }
    states.set(.claude, .unavailable)
    waitForSnapshot("Unavailable is reported separately from idle") { latest.states[.claude] == .unavailable }
    states.set(.workBuddy, .idle)
    waitForSnapshot("Last confirmed active agent finishes") { latest.states[.workBuddy] == .idle }
    check(!unexpectedlyIdle && ownedWorkAssertions().count == 2,
          "Unknown agent state preserves both assertions until every agent is confirmed idle")
    mustStayAwake = false
    states.set(.claude, .waiting)
    waitForSnapshot("Only a pending approval remains and both assertions are released") {
        latest.states[.claude] == .waiting && !latest.needsPower && !power.isEnabled
    }
    states.set(.claude, .unavailable)
    waitForSnapshot("A lost waiting signal does not start new protection") {
        latest.states[.claude] == .unavailable && !latest.needsPower
    }
    states.set(.claude, .active)
    waitForSnapshot("Approval resumes protection") { latest.needsPower && power.isEnabled }
    states.set(.claude, .idle)
    waitForSnapshot("The last task finishes") { !latest.needsPower && !power.isEnabled }
    check(ownedWorkAssertions().isEmpty, "macOS released the automatic session's assertions")
    monitor.stop()

    // Hold a slow reading across stop and restart. A late 'active' from that
    // session must not overwrite the next session's idle state or call its old listener.
    let began = DispatchSemaphore(value: 0)
    let resume = DispatchSemaphore(value: 0)
    var first = true  // Accessed only on the probe's serial queue.
    let slow = AgentActivityMonitor.Probe(.antigravity, every: 60) {
        if first {
            first = false
            began.signal()
            precondition(resume.wait(timeout: .now() + 5) == .success)
            return .active
        }
        return .idle
    }
    let restarting = AgentActivityMonitor(probes: [slow])
    defer { restarting.stop() }
    var staleDeliveries = 0
    var delivered: [AgentActivity] = []
    restarting.start { _ in staleDeliveries += 1 }
    check(began.wait(timeout: .now() + 5) == .success, "A previous session has a probe in flight")
    restarting.stop()
    restarting.start {
        if let state = $0.states[.antigravity] { delivered.append(state) }
    }
    resume.signal()
    waitForSnapshot("Restart samples the source afresh") { !delivered.isEmpty }
    check(staleDeliveries == 0 && delivered == [.idle], "Stopped sessions cannot publish late readings")
}
