import Foundation

/// Each provider gets a serial queue so a slow query can't delay another
/// agent's start or finish. All published snapshots are delivered on main.
final class AgentActivityMonitor {
    struct Probe {
        let kind: AgentKind
        let interval: TimeInterval
        let sample: () -> AgentActivity
        let queue: DispatchQueue

        init(_ kind: AgentKind, every interval: TimeInterval, sample: @escaping () -> AgentActivity) {
            self.kind = kind
            self.interval = interval
            self.sample = sample
            self.queue = DispatchQueue(label: "local.anik.WorkMode.activity." + kind.rawValue, qos: .utility)
        }
    }

    private let probes: [Probe]
    private var timers = [DispatchSourceTimer]()
    private var generation = 0
    private var snapshot = AgentSnapshot()

    init(probes: [Probe] = [
        Probe(.codex, every: 3, sample: CodexActivitySource().sample),
        Probe(.workBuddy, every: 3, sample: WorkBuddyActivitySource().sample),
        Probe(.antigravity, every: 3, sample: AntigravityActivitySource().sample),
        Probe(.claude, every: 5, sample: ClaudeActivitySource().sample)
    ]) {
        self.probes = probes
    }

    func start(_ onChange: @escaping (AgentSnapshot) -> Void) {
        stop()
        let session = generation
        snapshot = AgentSnapshot()
        for probe in probes {
            let timer = DispatchSource.makeTimerSource(queue: probe.queue)
            timer.schedule(deadline: .now(), repeating: probe.interval, leeway: .milliseconds(300))
            timer.setEventHandler { [weak self] in
                let state = probe.sample()
                DispatchQueue.main.async {
                    guard let self, self.generation == session, self.snapshot.states[probe.kind] != state else { return }
                    self.snapshot.states[probe.kind] = state
                    onChange(self.snapshot)
                }
            }
            timers.append(timer)
            timer.resume()
        }
    }

    func stop() {
        generation += 1
        timers.forEach { $0.cancel() }
        timers.removeAll()
    }
}
