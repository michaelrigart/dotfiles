// Claude and Codex usage at the right end of the status bar: Claude's active tagteam account on
// this computer, then on every other machine Herdr lists, each under its machine's name, then
// Codex once, as this computer last saw it. The numbers come from the TUI's usage.sh, called
// read-only one segment at a time, so the parsing rules live in one place.
// Not while the window is hidden: the first tick after it shows again refreshes what fell due.

import { View } from "gpui-kit";
import { h_flex } from "gpui-base";
import { exec, machines, theme, window } from "herdr";

// Through a shell, so $HOME is the home of the machine that runs it.
const SCRIPT = 'exec "$HOME/.config/herdr/usage.sh" "$@"';
const TICK = 2000; // how often it checks whether a refresh is due; runs nothing unless it is
const EVERY = 60000;
const TIMEOUT = 5000;
const DASH = "—";

// What a program prints on a machine (null: this one), or null when it did not answer.
async function ask(command, args, on) {
  try {
    const r = await exec(command, args, { on, timeout: TIMEOUT });
    // usage.sh ends on a Braille blank that insets the TUI's bar; it means nothing here.
    return r.code === 0 ? r.stdout.replace(/[\s⠀]+$/, "") : null;
  } catch {
    return null;
  }
}

const usage = (segment, on) => ask("/bin/sh", ["-c", SCRIPT, "sh", segment], on);

export default class Usage extends View {
  init(_props, cx) {
    this.host = ""; // this computer's name, as the other machines' names label theirs
    this.claude = "";
    this.codex = "";
    this.remote = {}; // machine name -> its Claude segment, a dash until it answers
    this.at = 0;
    cx.timer.every(TICK, (cx) => this.tick(cx));
    this.tick(cx);
  }

  tick(cx) {
    // The app keeps timers running while the window is hidden; null is no window (`herdr-app check`).
    if (window()?.visible === false || Date.now() - this.at < EVERY) return;
    this.at = Date.now();
    this.refresh(cx);
  }

  refresh(cx) {
    const names = machines().map((m) => m.name).filter((name) => name !== null);
    const remote = Object.fromEntries(names.map((name) => [name, this.remote[name] ?? DASH]));
    this.remote = remote;
    cx.spawn(async (cx) => {
      // Each answer shows when it arrives: a machine that is slow or away holds nothing back.
      const show = (answer, take) => answer.then((text) => { take(text); cx.notify(); });
      await Promise.all([
        this.host || show(ask("/bin/hostname", ["-s"], null), (text) => { this.host = text ?? ""; }),
        // This computer keeps what it showed when it does not answer: a missed minute is not news.
        show(usage("claude", null), (text) => { if (text !== null) this.claude = text || DASH; }),
        show(usage("codex", null), (text) => { if (text !== null) this.codex = text; }),
        // Another machine that does not answer shows a dash: it may be away for hours.
        ...names.map((name) => show(usage("claude", name), (text) => { remote[name] = text || DASH; })),
      ]);
    });
  }

  render() {
    const t = theme();
    const text = [
      this.claude && [this.host, this.claude].filter(Boolean).join(" "),
      ...Object.entries(this.remote).map(([name, claude]) => claude && `${name} ${claude}`),
      this.codex,
    ].filter(Boolean).join(" · ");
    return h_flex().size_full().px(14).items_center().justify_end()
      .bg(t.chrome).border_t(1).border_color(t.border)
      .text_size(11.8).text_color(t.muted)
      .child(text);
  }
}
