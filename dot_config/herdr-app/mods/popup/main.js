// The TUI's popups, for the app. Draws nothing; keys.json, the space menu and the "+" menu send it:
//   popup.lazygit      alt+g          lazygit, 90% x 90%
//   popup.scratch      alt+p          a scratch shell, 80% x 80%
//   popup.scrollback   alt+s          the focused terminal's scrollback in Neovim, 90% x 90%
//   popup.wt           cmd+shift+g    `wt` asking for a branch, 60% x 40%
//   popup.open         cmd+shift+o    the checkouts of a space on another machine, 60% x 40%;
//                                     in a space here, the same list in a tab
//
// Each is a terminal the core runs that no space holds, shown in a modal dialog over the window.
// The dialog closes by itself when its terminal ends, so a popup lasts as long as its program.
// Esc goes to the program (Neovim and lazygit need it), and `modal` keeps a click beside the
// dialog from closing it.
//
// The core runs it on this computer, so in a space on another machine lazygit and scratch open
// a tab there, as before. Scrollback, wt and open still run here, from the home folder; wt and
// open are given the machine and the space's folder, and do their work there.
//
// The space menu's New worktree is the one popup with a second way in, as is the "+" menu's New
// worktree row (michael-new-menu): each hands the folder over as props (`props.wt`) of an
// invisible overlay copy of this mod, which shows the wt popup there and closes itself. The
// menu's own tasks end with it, and a space it has just selected is not yet visible to the
// layout's copy, which would read the previous space. Both menus' Open worktree on another machine
// comes in the same way: `props.on` is the machine and `props.action` "new" or "open".

import { View, div } from "gpui-kit";
import { spaces, focused, run, hc, home, appHome, notify, openOverlay, closeOverlay, props, nextCommand } from "herdr";

// The person's interactive login shell around the program, as the app does for a tab's argv:
// a repository's mise tools reach lazygit's git hooks, and wt finds what it does in a tab.
const LOGIN = ["/bin/sh", "-c", 'exec "${SHELL:-/bin/zsh}" -lic \'exec "$@"\' popup "$@"', "sh"];

const COMMANDS = ["lazygit", "scratch", "scrollback", "wt", "open"];
const pickArgv = () => [`${appHome()}/bin/open-space`, "--pick"];

export default class Popup extends View {
  init(_props, cx) {
    if (props()?.wt) {
      // The menu's overlay copy: it draws nothing and has one job.
      cx.spawn(async (cx) => {
        try {
          await this.worktree(props().action, props().wt, props().on, cx);
        } catch (e) {
          notify({ title: "Popup worktree failed", body: String(e?.message ?? e), level: "warning" });
        }
        closeOverlay(props().overlay);
      });
      return;
    }
    // One at a time and in order: a second press while one is opening must not race it.
    cx.spawn(async (cx) => {
      for (;;) {
        const c = await nextCommand();
        try {
          if (COMMANDS.includes(c)) await this[c](cx);
        } catch (e) {
          notify({ title: `Popup ${c} failed`, body: String(e?.message ?? e), level: "warning" });
        }
      }
    });
  }

  // lazygit and scratch start where the focused terminal is now, else at the space's folder.
  async lazygit(cx) {
    return this.here(["lazygit"], "lazygit", 0.9, cx);
  }

  async scratch(cx) {
    return this.here([], "scratch", 0.8, cx);
  }

  async here(argv, name, size, cx) {
    const space = spaces().find((s) => s.active);
    if (space?.machine) return run("terminal.open", { ...(argv.length ? { argv } : {}), name });
    return this.show(argv, focused()?.cwd || space?.folder || home(), size, size, cx);
  }

  async scrollback(cx) {
    const f = focused();
    if (!f?.terminal) return;
    // A machine prefix ("hercules/t3") means the terminal is not on this computer, and neither
    // is its folder.
    const cwd = f.terminal.includes("/") ? null : f.cwd;
    return this.show([`${appHome()}/bin/edit-scrollback`, f.terminal], cwd || home(), 0.9, 0.9, cx);
  }

  async wt(cx) {
    // The space's own folder, not a pane's live one, which may have wandered into another checkout.
    const space = spaces().find((s) => s.active);
    return this.worktree("new", space?.folder || home(), space?.folder ? space.machine : null, cx);
  }

  async open(cx) {
    const space = spaces().find((s) => s.active);
    if (space?.machine && space.folder) return this.worktree("open", space.folder, space.machine, cx);
    run("terminal.open", { argv: pickArgv(), name: "open worktree" });
  }

  // The worktree popup for a folder, for the keys and for the menus' overlay copy alike.
  worktree(action, folder, on, cx) {
    const argv = action === "open" ? pickArgv() : [`${appHome()}/bin/wt-app`, "--prompt"];
    return this.show(on ? [...argv, "--on", on, folder] : argv, on ? home() : folder, 0.6, 0.4, cx);
  }

  async show(argv, cwd, width, height, cx) {
    // Without --cwd the terminal starts where the app does.
    const r = await hc(["run", "--bg", "--rm", "--json", "--no-parent", "--no-notify", "--cwd", cwd,
      ...(argv.length ? ["--", ...LOGIN, ...argv] : [])]);
    let address = null;
    try { address = JSON.parse(r.stdout).address; } catch {}
    if (r.code !== 0 || !address) throw new Error(r.stderr.trim() || "no terminal address");
    openOverlay({ kind: "dialog", modal: true, width, height, layout: { type: "block", content: { terminal: address } } });
    // The terminal should hold the keyboard; when the app has not handed it over after a moment, ask once.
    await new Promise((done) => cx.timer.after(50, () => done()));
    if (focused()?.terminal !== address) run("pane.focus", { terminal: address });
  }

  render() {
    return div();
  }
}
