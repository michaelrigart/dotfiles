// A space's agents, started on its terminals, for the nav mod (alt+a, alt+shift+a) and the space
// menu's Start, Wake and Park agents. A bare space holds plain shells whose core label michael.agent
// says which agent each is for ({"start":"claude"|"codex","cwd":"/abs"}), and a parked agent's shell
// holds {"park":{…}}; bin/space-agents up types the commands in, and park quits the idle agents. The
// twins of `slots` and `running` in patches/worktree-actions.js (its agentItems) decide the same
// membership.

import { terminals, exec, notify, appHome } from "herdr";

// A remote space's id and its terminals' addresses carry `<machine>/`; the herdr.space label on
// that machine's terminals does not.
const bareId = (space) => (space.machine ? space.id.slice(space.machine.length + 1) : space.id);

const isObject = (v) => !!v && typeof v === "object" && !Array.isArray(v);

const agentOf = (value) => {
  try {
    const v = JSON.parse(value);
    if (!isObject(v)) return null;
    return isObject(v.park) || v.start === "claude" || v.start === "codex" ? v : null;
  } catch {
    return null;
  }
};

const inSpace = (space, all) => {
  const id = bareId(space);
  const prefix = space.machine ? `${space.machine}/` : null;
  return all.filter((t) => {
    if ((t.labels ?? {})["herdr.space"] !== id) return false;
    const address = String(t.address ?? "");
    return prefix ? address.startsWith(prefix) : !address.includes("/");
  });
};

// The terminals of the space that an agent is waiting to start in, or to wake in (parked).
export function slots(space, all = terminals()) {
  const out = [];
  for (const t of inSpace(space, all)) {
    const label = agentOf(t.labels["michael.agent"]);
    if (label) out.push({ address: String(t.address ?? ""), label });
  }
  return out;
}

// The terminals of the space where an agent runs or may run: it reported claude-code or codex, or
// the app's own flag says its program is an agent (Program.agent: any agent, and the only sign of
// one that never reported). A parked terminal is none: the app keeps an agent's last report after
// it has quit. It errs towards offering Park; space-agents park judges and names what it keeps. The
// twin of `isRunning` in patches/worktree-actions.js.
export function running(space, all = terminals()) {
  return inSpace(space, all).filter((t) => {
    if (isObject(agentOf((t.labels ?? {})["michael.agent"])?.park)) return false;
    return ["claude-code", "codex"].includes(t.report?.app) || t.program?.agent === true;
  });
}

const toastOf = (space, body, level) => notify({ title: `Agents in ${space.name}`, body, level, timeout: 4000 });

const outputOf = (r) => [r.stdout, r.stderr].map((s) => String(s ?? "").trim()).filter(Boolean).join("\n");

// true: the run exited 0. false: the space has no slot (nothing was done), or the run failed (its
// exit status, or the exec itself); the outcome is shown either way. No tab is selected, before or
// after: the slots are plain shells until their commands are typed, and where the person is while
// the run lasts is theirs. Once the agents are up, the slots hold no label and alt+a jumps to the
// agents tab.
export async function startAgents(space) {
  const found = slots(space);
  if (found.length === 0) return false;
  const waking = found.some((s) => isObject(s.label.park));
  notify({ title: `${waking ? "Waking" : "Starting"} agents in ${space.name}`, level: "info", timeout: 2500 });
  let r;
  try {
    r = await exec(`${appHome()}/bin/space-agents`, ["up", bareId(space)], { on: space.machine ?? null, timeout: 120000 });
  } catch (e) {
    toastOf(space, String(e?.message ?? e), "warning");
    return false;
  }
  const body = outputOf(r);
  if (body || r.code !== 0) toastOf(space, body || `exit ${r.code}`, r.code === 0 ? "info" : "warning");
  return r.code === 0;
}

// true: the run exited 0. false: no agent runs in the space (nothing was done), or the run failed.
// space-agents park judges each agent and prints what it parked and what it kept.
export async function parkAgents(space) {
  if (running(space).length === 0) {
    notify({ title: `No agents running in ${space.name}`, level: "info", timeout: 2500 });
    return false;
  }
  notify({ title: `Parking agents in ${space.name}`, level: "info", timeout: 2500 });
  let r;
  try {
    r = await exec(`${appHome()}/bin/space-agents`, ["park", bareId(space)], { on: space.machine ?? null, timeout: 120000 });
  } catch (e) {
    toastOf(space, String(e?.message ?? e), "warning");
    return false;
  }
  toastOf(space, outputOf(r) || (r.code === 0 ? "Nothing was parked" : `exit ${r.code}`), r.code === 0 ? "info" : "warning");
  return r.code === 0;
}
