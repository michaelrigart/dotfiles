// Two rules live twice, on purpose: the slot rule, `slots` in mods/nav/agents.js (alt+a, Start and
// Wake agents) and the Start/Wake row of `agentItems` in patches/worktree-actions.js; and the
// running rule, `running` in mods/nav/agents.js (alt+shift+a, Park agents) and the Park row of
// `agentItems`. The menu clone imports only from its own folder. Run headless under jsc by
// tests/herdr-app.test.sh with both stubbed into one folder: the same tables of cases go through
// both, and each must give the expected answer, so the two cannot drift apart.
import { slots, running } from "./agents.js";
import { agentItems } from "./worktree-actions.js";

const check = (what, ok, got) => print(`  ${ok ? "PASS" : "FAIL"}: ${what}${ok ? "" : ` (got ${JSON.stringify(got)})`}`);

const label = (start, extra = {}) => JSON.stringify({ start, cwd: "/r", ...extra });
const local = { id: "sp1", name: "r", active: true };
const remote = { id: "otherbox/sp2", name: "far", machine: "otherbox", active: true };
const on = (space, address, value, spaceId = space.machine ? space.id.slice(space.machine.length + 1) : space.id) =>
  ({ address, labels: { "herdr.space": spaceId, ...(value === undefined ? {} : { "michael.agent": value }) } });

const cases = [
  ["a claude slot of a local space", local, [on(local, "t1", label("claude"))], true],
  ["a codex slot of a local space", local, [on(local, "t1", label("codex"))], true],
  ["a parked terminal of a local space", local, [on(local, "t1", JSON.stringify({ park: { app: "claude" } }))], true],
  ["a parked terminal with an empty record", local, [on(local, "t1", '{"park":{}}')], true],
  ["a parked terminal of a remote space", remote, [on(remote, "otherbox/t5", JSON.stringify({ park: { app: "codex" } }))], true],
  ["a park of null", local, [on(local, "t1", '{"park":null}')], false],
  ["a park of a string", local, [on(local, "t1", '{"park":"x"}')], false],
  ["a park of a list", local, [on(local, "t1", '{"park":[]}')], false],
  ["a park label of another space", local, [on(local, "t1", JSON.stringify({ park: {} }), "sp9")], false],
  ["a parked terminal of a remote machine, for the local space", local, [on(local, "otherbox/t1", JSON.stringify({ park: {} }))], false],
  ["a slot among terminals that are none", local, [{ address: "t0", labels: {} }, on(local, "t1", label("codex"))], true],
  ["a label of another space", local, [on(local, "t1", label("claude"), "sp9")], false],
  ["a terminal with no herdr.space label", local, [{ address: "t1", labels: { "michael.agent": label("claude") } }], false],
  ["a terminal with no labels at all", local, [{ address: "t1" }], false],
  ["a remote terminal labeled for the local space's id", local, [on(local, "otherbox/t1", label("claude"))], false],
  ["a remote space with a terminal of its machine", remote, [on(remote, "otherbox/t5", label("claude"))], true],
  ["a remote space with a local terminal labeled for its id", remote, [on(remote, "t5", label("claude"))], false],
  ["a remote space with a terminal of another machine", remote, [on(remote, "thirdbox/t5", label("claude"))], false],
  ["a label that is not JSON", local, [on(local, "t1", "{")], false],
  ["a label that is a list", local, [on(local, "t1", '["claude"]')], false],
  ["a label that is null", local, [on(local, "t1", "null")], false],
  ["a label that is a number", local, [on(local, "t1", "3")], false],
  ["a label that is a string", local, [on(local, "t1", '"claude"')], false],
  ["a start of x", local, [on(local, "t1", label("x"))], false],
  ["a label with no start", local, [on(local, "t1", '{"cwd":"/r"}')], false],
  ["a slot with no michael.agent label", local, [on(local, "t1")], false],
  ["no terminals", local, [], false],
];

for (const [what, space, terminals, want] of cases) {
  globalThis.__herdr = { calls: [], spaces: [space], terminals };
  const a = slots(space).length > 0;
  const b = agentItems(space.id).some(([label]) => label === "Start agents" || label === "Wake agents");
  check(`${what}: slots and agentItems say ${want}`, a === want && b === want, { slots: a, agentItems: b });
}

const agent = (space, address, extra, spaceId) => ({ ...on(space, address, undefined, spaceId), ...extra });
const runCases = [
  ["a terminal that reported claude-code", local, [agent(local, "t1", { report: { app: "claude-code" } })], true],
  ["a terminal that reported codex", local, [agent(local, "t1", { report: { app: "codex" } })], true],
  ["a terminal that reported another app", local, [agent(local, "t1", { report: { app: "pi" }, program: { agent: false } })], false],
  ["a terminal with no report whose program is flagged an agent", local, [agent(local, "t1", { report: null, program: { key: "claude", agent: true } })], true],
  ["a terminal whose program is flagged an agent, among others", local, [{ address: "t0", labels: {} }, agent(local, "t1", { program: { agent: true } })], true],
  ["a plain shell", local, [agent(local, "t1", { report: null, program: { key: "shell", shell: true, agent: false } })], false],
  ["a program named claude that is not flagged an agent", local, [agent(local, "t1", { program: { key: "claude", agent: false } })], false],
  ["a terminal with no program and no report", local, [agent(local, "t1", {})], false],
  ["an agent of another space", local, [agent(local, "t1", { report: { app: "codex" } }, "sp9")], false],
  ["an agent with no herdr.space label", local, [{ address: "t1", labels: {}, report: { app: "codex" } }], false],
  ["a remote terminal for the local space's id", local, [agent(local, "otherbox/t1", { report: { app: "codex" } })], false],
  ["a remote space's own terminal", remote, [agent(remote, "otherbox/t5", { report: { app: "claude-code" } })], true],
  ["a local terminal for a remote space's id", remote, [agent(remote, "t5", { report: { app: "claude-code" } })], false],
  ["a terminal of another machine for a remote space", remote, [agent(remote, "thirdbox/t5", { report: { app: "claude-code" } })], false],
  ["a parked terminal whose agent is gone", local, [on(local, "t1", JSON.stringify({ park: {} }))], false],
  ["a parked terminal that still shows its agent's last report", local, [{ ...on(local, "t1", JSON.stringify({ park: {} })), report: { app: "claude-code" }, program: { key: "claude", agent: true } }], false],
  ["a parked terminal beside a running agent", local, [{ ...on(local, "t1", JSON.stringify({ park: {} })), program: { agent: true } }, agent(local, "t2", { report: { app: "codex" } })], true],
  ["a start slot whose program is flagged an agent", local, [{ ...on(local, "t1", label("claude")), program: { agent: true } }], true],
  ["no terminals", local, [], false],
];

for (const [what, space, terminals, want] of runCases) {
  globalThis.__herdr = { calls: [], spaces: [space], terminals };
  const a = running(space).length > 0;
  const b = agentItems(space.id).some(([label]) => label === "Park agents");
  check(`${what}: running and agentItems say ${want}`, a === want && b === want, { running: a, agentItems: b });
}
