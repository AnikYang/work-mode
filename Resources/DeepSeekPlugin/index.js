import { randomUUID } from "node:crypto"
import { mkdirSync, renameSync, rmSync, writeFileSync } from "node:fs"
import { homedir } from "node:os"
import { join } from "node:path"

// A separate file per host context allows multiple CLI sessions and Desktop to
// overlap. No session names, prompts, tool arguments or outputs leave the host.
export function apply(ctx) {
  const folder = join(homedir(), "Library", "Application Support", "Work Mode", "DeepSeek")
  const file = join(folder, process.pid + "-" + randomUUID() + ".json")
  const temp = file + ".tmp"
  const created = Date.now()
  const running = new Map()
  const jobs = new Set()
  let previous
  let disposed = false

  function state() {
    if (jobs.size) return "active"
    for (const task of running.values()) {
      if (!task.waits.size || task.calls.size > task.waits.size) return "active"
    }
    return running.size ? "waiting" : "idle"
  }

  function publish() {
    if (disposed) return
    const activity = state()
    if (activity === previous) return
    try {
      mkdirSync(folder, { recursive: true, mode: 0o700 })
      writeFileSync(temp, JSON.stringify({ pid: process.pid, created, activity }), { mode: 0o600 })
      renameSync(temp, file)
      previous = activity
    } catch {
      // A missing or read-only status folder must never interrupt a task.
      try { rmSync(temp, { force: true }) } catch {}
    }
  }

  function setAgent({ agent, status }) {
    const session = agent.session
    if (status === "running") {
      if (!running.has(session)) running.set(session, { waits: new Set(), calls: new Set() })
    } else if (status === "idle") {
      running.delete(session)
    }
    publish()
  }

  const global = { global: true }
  ctx.on("agent/status", setAgent, global)
  ctx.on("agent/disposed", ({ agent }) => setAgent({ agent, status: "idle" }), global)
  ctx.on("session/event", (session, event) => {
    const task = running.get(session)
    switch (event.type) {
      case "approval/asked": task?.waits.add(event.data.id); break
      case "approval/decided": task?.waits.delete(event.data.id); break
      case "tool/call": task?.calls.add(event.data.callId); break
      case "tool/result": task?.calls.delete(event.data.message?.source?.callId); break
      case "job/registered": jobs.add(event.data.jobId); break
      case "job/settled": jobs.delete(event.data.jobId); break
      default: return
    }
    publish()
  }, global)

  // Observe the Host's foreground wait only. Delegate the answer to the
  // original provider, including cancellation and timed-out questions.
  ctx.on("user-questions/request", async (request, next) => {
    const task = running.get(request.agent?.session)
    if (!task || request.signal?.aborted) return next()
    const token = Symbol()
    const resume = () => {
      if (task.waits.delete(token)) publish()
    }
    task.waits.add(token)
    request.signal?.addEventListener("abort", resume, { once: true })
    publish()
    try { return await next() }
    finally {
      request.signal?.removeEventListener("abort", resume)
      resume()
    }
  }, { global: true, prepend: true })

  // When a profile reloads mid-turn, seed the snapshot from live registries.
  const agents = ctx.get("agents")?.list() ?? []
  const registry = ctx.get("jobs")
  for (const agent of agents) setAgent({ agent, status: agent.status })
  if (registry) {
    for (const owner of [undefined, ...agents.map(agent => agent.session.id)]) {
      for (const job of registry.list(owner)) {
        if (job.status === "running" || job.status === "stopping") jobs.add(job.id)
      }
    }
    ctx.effect(() => registry.events.subscribe({ owners: "all" }, event => {
      if (event.type === "registered") jobs.add(event.job.id)
      else if (event.type === "settled" || event.type === "removed") jobs.delete(event.job.id)
      else return
      publish()
    }))
  }
  publish()
  ctx.effect(() => () => {
    // Leave a final idle state even on a hot reload in the same host.
    // Work Mode prunes the record once the process exits.
    running.clear()
    jobs.clear()
    publish()
    disposed = true
  })
}
