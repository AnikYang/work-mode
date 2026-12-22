// Work Mode · OpenCode session events
import { spawn } from "node:child_process"

const helper = __WORK_MODE_HELPER__
const actions = {
  "session.idle": "end",
  "session.deleted": "end",
  "permission.asked": "wait",
  "permission.replied": "resume",
  "form.created": "wait",
  "form.replied": "resume",
  "form.cancelled": "resume",
  "question.asked": "wait",
  "question.replied": "resume",
  "question.rejected": "resume"
}

// Serialize notifications without delaying the agent's own event loop.
let pending = Promise.resolve()
const states = new Map()
function observe(event) {
  const data = event.data ?? event.properties
  const sessionID = data?.sessionID ?? data?.form?.sessionID ?? data?.info?.id ?? event.aggregateID
  if (!sessionID) return
  let action = actions[event.type]
  if (event.type === "session.status") {
    action = data.status?.type === "idle" ? "end" : "start"
  }
  if (!action || states.get(sessionID) === action) return
  if (action === "end") states.delete(sessionID)
  else states.set(sessionID, action)
  pending = pending.then(() => new Promise(resolve => {
    const child = spawn(helper, ["OpenCode", action], {stdio: ["pipe", "ignore", "ignore"], timeout: 2000})
    child.on("error", resolve)
    child.on("close", resolve)
    child.stdin.on("error", () => {})
    child.stdin.end(JSON.stringify({sessionID}))
  })).catch(() => {})
}

// OpenCode 2 uses a server-side async event stream. OpenCode 1 calls event().
const sdk = await import("@opencode/plugin").catch(() => undefined)
export default sdk?.Plugin?.define ? sdk.Plugin.define({
  id: "work-mode",
  setup(ctx) {
    const controller = new AbortController()
    const types = ["session.status", "session.idle", "session.deleted", "permission.asked", "permission.replied",
      "form.created", "form.replied", "form.cancelled"]
    async function listen() {
      for await (const event of ctx.event.subscribe({types, signal: controller.signal})) observe(event)
    }
    listen().catch(() => {})
    return () => controller.abort()
  }
}) : async () => ({event: async ({event}) => observe(event)})
