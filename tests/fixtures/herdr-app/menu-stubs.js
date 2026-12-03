// Headless stand-ins for what patches/worktree-actions.js and the new-menu mod import ("gpui-kit",
// "gpui-base" and "herdr"), so the "+" menu's rows run under jsc. An element builder is one
// chainable Proxy: any method returns it, and `when(cond, fn)` applies fn when cond holds. The
// herdr functions read what a test puts in globalThis.__herdr ({ spaces, panes, keys, window,
// theme, props, shared }) and record every call that does something in its `calls`, as
// [name, args].

const app = () => globalThis.__herdr;
const record = (name) => (...args) => { app().calls.push([name, args]); };

const chain = () => {
  const proxy = new Proxy(function () {}, {
    get(_, prop) {
      if (typeof prop === "symbol" || prop === "then") return undefined;
      if (prop === "when") return (cond, fn) => { if (cond) fn(proxy); return proxy; };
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
export const keys = () => app().keys ?? [];
export const window = () => app().window ?? { platform: "macos" };
export const theme = () => app().theme ?? new Proxy({}, { get: (_, k) => String(k) });
export const props = () => app().props ?? { overlay: "overlay-1" };
export const shared = (key) => app().shared?.[key];
export const appHome = () => "/app";

export const run = record("run");
export const openOverlay = record("openOverlay");
export const closeOverlay = record("closeOverlay");
export const setShared = record("setShared");
export const exec = async (...args) => { record("exec")(...args); return { code: 0, stdout: "", stderr: "" }; };
export const knownAgents = async (...args) => { record("knownAgents")(...args); return []; };
