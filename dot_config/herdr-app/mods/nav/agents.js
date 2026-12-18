// A space's agents, started on its terminals, for the nav mod (alt+a) and the space menu's Start
// agents. A bare space holds plain shells whose core label michael.agent says which agent each is
// for ({"start":"claude"|"codex","cwd":"/abs"}); bin/space-agents up types the commands in. The
// twin of `slots` in patches/worktree-actions.js (its agentItems) decides the same membership.

import { terminals, exec, notify, appHome } from "herdr";

// A remote space's id and its terminals' addresses carry `<machine>/`; the herdr.space label on
// that machine's terminals does not.
const bareId = (space) => (space.machine ? space.id.slice(space.machine.length + 1) : space.id);

const agentOf = (value) => {
  try {
    const v = JSON.parse(value);
    return v && typeof v === "object" && !Array.isArray(v) && (v.start === "claude" || v.start === "codex") ? v : null;
  } catch {
    return null;
  }
};

// The terminals of the space that a bare-space agent is waiting to start in.
export function slots(space, all = terminals()) {
  const id = bareId(space);
  const prefix = space.machine ? `${space.machine}/` : null;
  const out = [];
  for (const t of all) {
    const labels = t.labels ?? {};
    if (labels["herdr.space"] !== id) continue;
    const address = String(t.address ?? "");
    if (prefix ? !address.startsWith(prefix) : address.includes("/")) continue;
    const label = agentOf(labels["michael.agent"]);
    if (label) out.push({ address, label });
  }
  return out;
}

// true: the run exited 0. false: the space has no slot (nothing was done), or the run failed (its
// exit status, or the exec itself); the outcome is shown either way. No tab is selected, before or
// after: the slots are plain shells until their commands are typed, and where the person is while
// the run lasts is theirs. Once the agents are up, the slots hold no label and alt+a jumps to the
// agents tab.
export async function startAgents(space) {
  if (slots(space).length === 0) return false;
  notify({ title: `Starting agents in ${space.name}`, level: "info", timeout: 2500 });
  let r;
  try {
    r = await exec(`${appHome()}/bin/space-agents`, ["up", bareId(space)], { on: space.machine ?? null, timeout: 120000 });
  } catch (e) {
    notify({ title: `Agents in ${space.name}`, body: String(e?.message ?? e), level: "warning", timeout: 4000 });
    return false;
  }
  const body = [r.stdout, r.stderr].map((s) => String(s ?? "").trim()).filter(Boolean).join("\n");
  if (body || r.code !== 0) {
    notify({ title: `Agents in ${space.name}`, body: body || `exit ${r.code}`, level: r.code === 0 ? "info" : "warning", timeout: 4000 });
  }
  return r.code === 0;
}
