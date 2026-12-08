// Headless stand-ins for what patches/phases.js, patches/rows.js and the usage mod import
// ("gpui-kit", "gpui-base" and "herdr"), so their logic runs under jsc. A builder records what it was told:
// `kids` (child, children), `calls` ([method, args] for every other method) and `handlers`
// (on_*); `when(cond, fn)` applies fn when cond holds. Tests read that structure back.

class Node {
  constructor(tag, args) {
    this.tag = tag;
    this.args = args;
    this.kids = [];
    this.calls = [];
    this.handlers = {};
  }
}

function builder(tag, args = []) {
  const node = new Node(tag, args);
  const proxy = new Proxy(node, {
    get(target, prop) {
      if (prop in target) return target[prop];
      return (...a) => {
        if (prop === "child") target.kids.push(a[0]);
        else if (prop === "children") target.kids.push(...a[0]);
        else if (prop === "when") { if (a[0]) a[1](proxy); }
        else {
          target.calls.push([prop, a]);
          if (prop.startsWith("on_")) target.handlers[prop] = a[a.length - 1];
        }
        return proxy;
      };
    },
  });
  return proxy;
}

export const div = () => builder("div");
export const h_flex = () => builder("h_flex");
export const svg = (path) => builder("svg", [path]);

// The spaces and panes Herdr lists, as a test sets them.
let listedSpaces = [];
let listedPanes = [];
export const spaces = () => listedSpaces;
export const setSpaces = (s) => { listedSpaces = s; };
export const panes = () => listedPanes;
export const setPanes = (p) => { listedPanes = p; };
export const run = () => {};
// What exec answers and which machines Herdr lists, as a test sets them.
let answer = async () => ({ code: 1, stdout: "", stderr: "" });
export const exec = (...a) => answer(...a);
export const setExec = (f) => { answer = f; };
let listed = [{ name: null, layout: "ready" }];
export const machines = () => listed;
export const setMachines = (m) => { listed = m; };
export const home = () => "/home";
export const appHome = () => "/app";
// What notify was given, in order.
export const notices = [];
export const notify = (n) => { notices.push(n); };
// A key's command reaches the newest waiter: each Phases keeps one pending.
const waiting = [];
export const nextCommand = () => new Promise((r) => waiting.push(r));
export const sendCommand = (c) => waiting.pop()?.(c);
// A watch never ends on its own; a test delivers the paths that changed under a folder with fireWatch.
const watchers = {};
export const watchFolder = (dir) => new Promise((r) => (watchers[dir] ??= []).push(r));
export const fireWatch = (dir, paths) => { for (const r of watchers[dir]?.splice(0) ?? []) r(paths); };
export const theme = () => new Proxy({}, { get: (_, k) => String(k) });
export class View {}

// The app's window as a test sets it; null is no window at all, as in `herdr-app check`.
let shownWindow = { visible: true };
export const window = () => shownWindow;
export const setWindow = (w) => { shownWindow = w; };

// The guard's side of the app: Herdr's version, the values every mod shares (kept as JSON, as the
// app persists them), the files it reads and writes, and whether `herdr-app check` is loading it.
let appUpdates = { app: { version: "1.0.0" } };
export const updates = () => appUpdates;
export const setUpdates = (u) => { appUpdates = u; };
let sharedValues = {};
export const shared = (key) => sharedValues[key];
export const setShared = (key, value) => { sharedValues[key] = JSON.parse(JSON.stringify(value)); return null; };
export const clearShared = () => { sharedValues = {}; };
export const files = {};
export const readTextFile = async (path) => files[path] ?? null;
export const writeTextFile = async (path, text) => { files[path] = text; return null; };
let isChecking = false;
export const checking = () => isChecking;
export const setChecking = (c) => { isChecking = c; };
