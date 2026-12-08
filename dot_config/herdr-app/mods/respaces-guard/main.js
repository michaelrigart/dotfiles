// Keep michael-menu, michael-spaces, michael-new-menu and michael-tabs in step with the app and with
// this setup's patches. The app updates itself almost daily and a clone is never updated, and
// patches/*.js or bin/patch-mod can change while the app runs: either way bin/respaces must make
// all four again.
// At start, and every 60 s after, it hashes patches/*.js and bin/patch-mod. It runs respaces when
// the hash differs from the last attempt's, and at start also when the app's version is not the
// one the last successful run recorded or the last attempt failed. A failed run is not retried
// until the next start. One run at a time. On a version change that fails, or a patch-mod edit
// that no longer matches, it says so: the clones are then plain copies of Herdr's mods (no phase
// badges, no worktree items) and nothing else shows it. Draws nothing.
//
// The first start has no version record: the clones on disk were built on this version, so it is
// recorded and nothing runs for it. bin/respaces replaces the four clones only, never this mod.

import { View, div } from "gpui-kit";
import { exec, readTextFile, writeTextFile, machines, updates, appHome, shared, setShared, notify, checking } from "herdr";

const KEY = "respaces.version"; // the Herdr version bin/respaces last finished on
const PATCHES = "respaces.patches"; // { hash, ok }: what the last attempt was run for, and whether it exited 0
const EVERY = 60000; // how often the patch files are hashed again
const POLL = 1500; // how often it looks whether this computer's layout has loaded
const RUN_MS = 600000; // the most exec allows: it clones four times (five on a first run) and checks four
const SHOWN = 8000; // a success is news for a moment
// A failure must outlast a glance. herdr.d.ts documents no "until dismissed" for notify, so
// this is the longest timeout the app documents anywhere; a click dismisses it sooner.
const STAYS = 600000;

// Module scope is shared by every copy of this version, so a second init (a layout switch
// back, another copy) finds the run already started, and the timer and the start check share
// one run at a time.
let started = false;
let running = false;

// A hash of what the clones are patched with; the shell's glob sorts the files. A pipeline would
// hide a failed shasum, so the first step is checked before the second.
const HASH = 'h=$(shasum -a 256 "$1"/patches/*.js "$1"/bin/patch-mod) && printf %s "$h" | shasum -a 256';

const lastLine = (text) => text.split("\n").map((l) => l.trim()).filter(Boolean).pop() ?? "";

// null when it cannot be taken: no run on that account.
async function patchHash() {
  try {
    const r = await exec("/bin/sh", ["-c", HASH, "sh", appHome()]);
    return (r.code === 0 && r.stdout.trim().split(/\s+/)[0]) || null;
  } catch {
    return null;
  }
}

// Replaces the file: writeTextFile only overwrites what it was told it is looking at.
async function writeLog(path, text) {
  let current = null;
  try { current = await readTextFile(path); } catch {}
  await writeTextFile(path, text, current);
}

export default class RespacesGuard extends View {
  init(_props, cx) {
    // `herdr-app check` runs init for real; it must not rebuild anything or record anything.
    if (started || checking()) return;
    started = true;
    cx.spawn(async (cx) => {
      // Not before this computer's layout has loaded, as in mods/resume: respaces needs the
      // app's window, and right after a start `updates()` and the layout are still settling.
      while (machines().find((m) => m.name === null)?.layout !== "ready") {
        await new Promise((done) => cx.timer.after(POLL, () => done()));
      }
      cx.timer.every(EVERY, () => this.check(false));
      await this.check(true);
    });
  }

  async check(atStart) {
    if (running) return;
    running = true;
    try {
      const hash = await patchHash();
      const version = updates()?.app?.version;
      const cause = this.cause(atStart, hash, version);
      if (cause) await this.rebuild(cause, hash, version);
    } finally {
      running = false;
    }
  }

  // "version", "patches" or null: why respaces should run now.
  cause(atStart, hash, version) {
    const last = shared(PATCHES);
    const changed = hash !== null && last?.hash !== hash;
    if (!atStart) return changed ? "patches" : null;
    if (version) {
      const recorded = shared(KEY);
      if (!recorded) setShared(KEY, version);
      else if (recorded !== version) return "version";
    }
    return changed || (hash !== null && !last.ok) ? "patches" : null;
  }

  async rebuild(cause, hash, version) {
    const log = `${appHome()}/respaces.log`;
    const what = cause === "version" ? `Herdr ${version}` : "Patches changed";
    let r;
    try {
      r = await exec(`${appHome()}/bin/respaces`, [], { timeout: RUN_MS });
    } catch (e) {
      // It did not start, or was cut off at the timeout (a half-done run can leave a clone
      // aside): the same as a failure, with the reason in place of its output.
      r = { code: -1, stdout: "", stderr: `respaces did not finish: ${e?.message ?? e}\n` };
    }
    try {
      await writeLog(log, `exit ${r.code}\n--- stdout ---\n${r.stdout}\n--- stderr ---\n${r.stderr}\n`);
    } catch {}
    setShared(PATCHES, { hash, ok: r.code === 0 });

    if (r.code === 0) {
      if (version) setShared(KEY, version);
      return notify({ title: `${what}: sidebar, space menu, "+" menu and tab bar rebuilt`, level: "info", timeout: SHOWN });
    }
    // patch-mod's and respaces' own messages go to stderr; what the failed step printed last
    // says which part it was.
    const why = lastLine(r.stderr) || lastLine(r.stdout) || `exit ${r.code}`;
    // Only a patch-mod edit that no longer matches leaves the plain Herdr mods behind.
    const plain = /edit \d+ matches \d+ times/.test(why)
      ? ` The space menu, sidebar, "+" menu or tab bar are Herdr's plain versions until bin/patch-mod is updated; ask Claude to do it.`
      : "";
    notify({
      title: `${what}: respaces failed`,
      body: `${why}${plain} Log: ${log}`,
      level: "warning",
      timeout: STAYS,
    });
  }

  render() {
    return div();
  }
}
