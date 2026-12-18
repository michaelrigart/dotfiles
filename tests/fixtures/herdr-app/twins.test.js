// The slot rule lives twice, on purpose: `slots` in mods/nav/agents.js (alt+a, Start agents) and
// `hasSlot`, behind `agentItems`, in patches/worktree-actions.js (whether the menu shows Start
// agents), because the menu clone imports only from its own folder. Run headless under jsc by
// tests/herdr-app.test.sh with both stubbed into one folder: the same table of cases goes through
// both, and each must give the expected answer, so the two cannot drift apart.
import { slots } from "./agents.js";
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
  const b = agentItems(space.id).length > 0;
  check(`${what}: slots and agentItems say ${want}`, a === want && b === want, { slots: a, agentItems: b });
}
