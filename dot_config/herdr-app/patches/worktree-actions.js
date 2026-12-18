// What the michael-menu clone does for a space's worktree items: New worktree, Open worktree
// and Retire worktree, its Start agents item, and the michael-new-menu clone for the "+" menu's New and Open rows
// (plusRow). New worktree opens mods/popup's wt prompt; Open and Retire run one of
// ~/.config/herdr-app/bin's scripts in a tab, where its prompt and its output stay readable.
// On another machine Open is a popup too: a tab there could not select a space on this screen.
//
// Source of truth: ~/.config/herdr-app/patches/worktree-actions.js. bin/respaces copies it
// into the michael-menu and michael-new-menu clones of Herdr's `menu` and `new-menu` mods; edit
// it here, then run respaces.
//
// The menu closes itself the moment an item is chosen, and an overlay's unfinished tasks end
// with it. So nothing here waits: checkoutPlan() runs while the menu is open, and worktree()
// only reads what the window already knows.

import { run, spaces, terminals, exec, appHome, openOverlay } from "herdr";

const bin = (name) => `${appHome()}/bin/${name}`;

// The checkout a space was made at: its top level and the main checkout, the first entry of
// `git worktree list`, as wt's own _wt_primary reads it. `folder`: the space's own `.folder`
// (for Retire the menu passes that, not a pane's live folder, which may have wandered into another
// checkout). `on`: the machine it is on when that is another one; null when it lacks the scripts.
export async function checkoutPlan(folder, on) {
  const [top, listed, scripts] = await Promise.all([
    exec("git", ["rev-parse", "--show-toplevel"], { cwd: folder, on }),
    exec("git", ["worktree", "list", "--porcelain"], { cwd: folder, on }),
    on ? exec("/bin/test", ["-x", bin("retire")], { on }) : { code: 0 },
  ]);
  const main = /^worktree (.+)$/m.exec(listed.stdout)?.[1];
  if (top.code !== 0 || listed.code !== 0 || scripts.code !== 0 || !main) return null;
  return { top: top.stdout.replace(/\n$/, ""), main };
}

// `args`: the item's { space, action }. `plan`: checkoutPlan() of that space.
export function worktree(args, plan) {
  const space = spaces().find((s) => s.id === args.space);
  if (!space || !plan) return;
  if (args.action === "retire") return retire(space, plan);
  // The wt popup is shown by an invisible copy of mods/popup, opened here with the folder as
  // its props: the menu's tasks end with it, and the selection below is not yet visible to the
  // layout's copy, which would run wt in the space that was active before. A window, since a
  // stray click or Esc would close a popup before it has opened the prompt; 2 px, since up to 1
  // is a share of the window.
  if (args.action === "new" || space.machine) {
    const props = { wt: plan.top, on: space.machine ?? null, action: args.action };
    openOverlay({ mod: "popup", kind: "window", frame: "none", width: 2, height: 2, props });
    run("space.select", { id: space.id });
    return;
  }
  // open-space works from inside the repository, which the tab starts in. A tab does not bring
  // its space forward, and its prompt is what the person is waiting for.
  run("tab.new", { space: space.id, folder: plan.top, name: "open worktree", argv: [bin("open-space"), "--pick"] });
  run("space.select", { id: space.id });
}

// Whether a space holds a terminal waiting for its agent to be started: the twin of `slots` in
// mods/nav/agents.js, which decides the same membership. A terminal of the space carries
// `herdr.space` = the space's bare id and a michael.agent label of {"start":"claude"|"codex",...};
// on another machine its address starts with `<machine>/`, here it has no `/`.
function hasSlot(space) {
  const id = space.machine ? space.id.slice(space.machine.length + 1) : space.id;
  const prefix = space.machine ? `${space.machine}/` : null;
  return terminals().some((t) => {
    const labels = t.labels ?? {};
    if (labels["herdr.space"] !== id) return false;
    const address = String(t.address ?? "");
    if (prefix ? !address.startsWith(prefix) : address.includes("/")) return false;
    try {
      const v = JSON.parse(labels["michael.agent"]);
      return Boolean(v) && typeof v === "object" && !Array.isArray(v) && (v.start === "claude" || v.start === "codex");
    } catch {
      return false;
    }
  });
}

// The menu's Start agents row for a space, [] when it has nothing to start. The menu works the
// rows out once, as it opens, so the row chosen is the row shown.
export function agentItems(spaceId) {
  const space = spaces().find((s) => s.id === spaceId);
  return space && hasSlot(space) ? [["Start agents", "agents", { space: spaceId }]] : [];
}

// Start agents, as alt+a does: the nav mod's invisible copy starts the space's agents and closes
// itself (the menu's own tasks end with it). No tab is selected: the space is.
// Start agents selects nothing: focus stays where it was, as with alt+a (the slots are plain shells
// until the start has typed into them).
export function agents(args) {
  openOverlay({ mod: "nav", kind: "window", frame: "none", width: 2, height: 2, props: { agents: args.space } });
}

// A "+" menu row: [action, hint, enabled] for row(). The space is the active one, so its own
// folder is the checkout and nothing is looked up.
export function plusRow(action, space) {
  return [() => worktree({ space: space.id, action }, { top: space.folder }), "", Boolean(space?.folder)];
}

// The retire tab goes in the main checkout's space, else in a new space at the main checkout:
// never in a space that may close (wt puts every worktree beside the main checkout, and retire
// refuses any other folder). What closes, and whether it may, is checkout-spaces' to decide.
// Space and tab are on the machine the checkout is on.
function retire(space, { top, main }) {
  const machine = space.machine ?? "";
  const target = spaces().find((s) => (s.machine ?? "") === machine && s.folder === main);
  const argv = [bin("retire"), top];
  if (target) {
    run("tab.new", { space: target.id, folder: main, name: "retire", argv });
    run("space.select", { id: target.id });
  } else {
    run("space.new", { name: main.replace(/\/+$/, "").split("/").pop(), folder: main, tab: "retire", argv, machine });
  }
}
