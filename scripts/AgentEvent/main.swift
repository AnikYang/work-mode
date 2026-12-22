import Foundation

// Hooks are strictly observational. A failed read must never prevent the
// calling tool from completing a prompt, command, permission check or exit.
let args = CommandLine.arguments
guard args.count == 3, let kind = AgentKind(rawValue: args[1]),
      let action = AgentEvents.Action(rawValue: args[2]) else { exit(0) }
if kind == .gemini { print("{}") }
if kind == .cursor && action == .start { print(#"{"continue":true}"#) }
guard let owner = AgentEvents.Owner.host() else { exit(0) }
let input = FileHandle.standardInput.readData(ofLength: 8 * 1024 * 1024)
if let payload = try? JSONSerialization.jsonObject(with: input) as? [String: Any] {
    if action == .background && kind == .kimi {
        KimiActivitySource.recordBackgroundTask(payload: payload, ownerPID: owner.pid)
    } else {
        try? AgentEvents().record(kind, action: action, payload: payload, owner: owner)
    }
}
