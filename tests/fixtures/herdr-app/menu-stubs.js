// Headless stand-ins for what patches/worktree-actions.js and the menu, new-menu and popup mods
// import ("gpui-kit", "gpui-base" and "herdr"), so they run under jsc. An element builder is one
// chainable Proxy: any method returns it, and `when(cond, fn)` applies fn when cond holds. The
// herdr functions read what a test puts in globalThis.__herdr ({ spaces, panes, terminals, focused,
// keys, window, theme, props, shared, machines, files, exec, hc, commands, drawn, clicks }) and record every call that does
// something in its `calls`, as [name, args]; `drawn` and `clicks` are arrays that collect what a render
// draws (see chain). `exec` and `hc` are functions that answer for the app's (`hc` answers one
// default object without it); `files` maps a path to what readTextFile reads there; `commands` are
// the ones nextCommand gives before it waits forever.

const app = () => globalThis.__herdr;
const record = (name) => (...args) => { app().calls.push([name, args]); };

const chain = () => {
  const proxy = new Proxy(function () {}, {
    get(_, prop) {
      if (typeof prop === "symbol" || prop === "then") return undefined;
      if (prop === "when") return (cond, fn) => { if (cond) fn(proxy); return proxy; };
      // What a render draws, for a test to read: its non-empty text children, in order (`drawn`), and
      // its click handlers (`clicks`), when the test set those arrays.
      if (prop === "child") return (x) => { if (typeof x === "string" && x) app()?.drawn?.push(x); return proxy; };
      if (prop === "on_click") return (fn) => { app()?.clicks?.push(fn); return proxy; };
      return () => proxy;
    },
  });
  return proxy;
};

export class View {}
export const div = chain;
export const svg = chain;
export const image = chain;
export const h_flex = chain;
export const v_flex = chain;

export const spaces = () => app().spaces ?? [];
export const panes = () => app().panes ?? [];
export const terminals = () => app().terminals ?? [];
export const focused = () => app().focused ?? null;
export const keys = () => app().keys ?? [];
export const machines = () => app().machines ?? [{ name: null, layout: "ready" }];
export const window = () => app().window ?? { platform: "macos" };
export const theme = () => app().theme ?? new Proxy({}, { get: (_, k) => String(k) });
export const props = () => app().props ?? { overlay: "overlay-1" };
export const shared = (key) => app().shared?.[key];
export const appHome = () => "/app";
export const home = () => "/home";

export const run = record("run");
export const openOverlay = record("openOverlay");
export const closeOverlay = record("closeOverlay");
export const setShared = record("setShared");
export const notify = record("notify");
export const nextCommand = () => {
  const c = app().commands?.shift();
  return c ? Promise.resolve(c) : new Promise(() => {});
};
export const exec = async (...args) => {
  record("exec")(...args);
  return app().exec ? app().exec(...args) : { code: 0, stdout: "", stderr: "" };
};
export const readTextFile = async (path) => {
  const text = app().files?.[path];
  if (text === undefined) throw new Error(`no such file: ${path}`);
  return text;
};
export const hc = async (...args) => {
  record("hc")(...args);
  return app().hc ? app().hc(...args) : { code: 0, stdout: '{"address":"t1"}', stderr: "" };
};
export const knownAgents = async (...args) => { record("knownAgents")(...args); return []; };
