import "@testing-library/jest-dom/vitest";

// Node 25+ has a global Web Storage of its own (inert without --localstorage-file) that shadows jsdom's, so a test that
// calls localStorage.clear() finds no method. Point the globals at the jsdom window's storage, which behaves like a browser.
const dom = (globalThis as { jsdom?: { window: Window } }).jsdom;
if (dom) {
  for (const key of ["localStorage", "sessionStorage"] as const) {
    Object.defineProperty(globalThis, key, { value: dom.window[key], configurable: true, writable: true });
  }
}
