// A component in the browser: its scope, its render, its events, [(model)] and its server blocks.

import { batch, effect } from "./signals.js";
import { createScope } from "./scope.js";
import { readPayload } from "../net/token.js";
import { morph, ownerOf } from "../dom/morph.js";
import { MODEL_EVENTS, declaredTypes, dispatch, eventData, listen, typedModels } from "./events.js";
import { actionEnvelope, blockEnvelope, mountEnvelope, refreshEnvelope } from "../net/protocol.js";
import { browserAreas, restoreStores, saveStores } from "./store.js";
import { browserInfo } from "../dom/browser.js";

const INPUT_DELAY_MS = 100;
// The first segment of a path that names a component of the layout (the server's ChildPath reads the same word).
const LAYOUT_SEGMENT = "_layout";
// The shells already asked for: a morph can run again before the answer comes back.
const requested = new WeakSet();

// The data-path of each component from the view down to this one (the view has none).
// A root of the layout sits outside the view, so its path starts with the segment ChildPath reads from the layout.
export function pathOf(root) {
  const path = [];
  for (let el = root; el; el = ownerOf(el)) {
    if (el.dataset.path) path.unshift(el.dataset.path);
    if (el.hasAttribute("data-layout")) path.unshift(LAYOUT_SEGMENT);
  }
  return path;
}

export function mountComponent(root, { module, runtime }) {
  const scope = createScope({ module, payload: readPayload(root.dataset.snapshot) });
  const context = { root, module, scope, runtime, timers: new WeakMap(), listened: new Set() };
  // Created before the typed replay below: the typed value then differs from the first run, and it reaches the parent.
  watchModel(root, scope, runtime);
  // The storage is only touched by a component that keeps a state in it.
  const stores = module.stores ?? {};
  const areas = Object.keys(stores).length ? browserAreas() : null;
  if (areas) restoreStores(stores, module.types ?? {}, scope, areas);
  // Text typed before the mount wins over the snapshot, so the first render keeps it.
  const typed = typedModels(root);
  for (const { el, value } of typed) scope.setModel(el.dataset.model, value);

  effect(() => {
    morph(root, module.render(scope.$));
    if (areas) saveStores(stores, module.types ?? {}, scope, areas);
    // Deferred, so this effect does not track the children's signals.
    queueMicrotask(() => {
      syncChildInputs(root, runtime);
      mountNewChildren(root, runtime);
      runtime.hooks.sync(root, { owner: root, update: true });
    });
    for (const type of declaredTypes(root)) listen(context, type, invokeHandler);
  });
  for (const type of MODEL_EVENTS) listen(context, type, invokeHandler);
  for (const [id, deps] of Object.entries(module.blocks ?? {})) watchBlock(context, id, deps);
  // Replayed once the listeners exist, so the field's handlers run as if the typing came after the mount.
  for (const { el } of typed) el.dispatchEvent(new Event(modelEvent(el), { bubbles: true }));
  // Clicks and submits held before the mount run through the same delegation, after the typing.
  for (const ev of runtime.takeEarlyEvents?.(root) ?? []) dispatch(context, ev, invokeHandler);

  // A burst of input changes sends one refresh, INPUT_DELAY_MS after the last one.
  const refreshInputs = () => exchange(context, (params) => refreshEnvelope({ ...params, inputs: scope.inputs() }));
  let inputTimer;
  return {
    scope,
    refresh: () => exchange(context, refreshEnvelope),
    setInputs(values) {
      if (!scope.setInputs(values)) return;
      clearTimeout(inputTimer);
      inputTimer = setTimeout(refreshInputs, INPUT_DELAY_MS);
    },
  };
}

const modelEvent = (el) => (el.localName === "select" || el.type === "checkbox" || el.type === "radio" ? "change" : "input");

// The data-inputs the parent's render writes on each direct child reach that child.
export function syncChildInputs(root, runtime) {
  for (const el of root.querySelectorAll("[data-component][data-inputs]")) {
    if (ownerOf(el) !== root) continue;
    runtime.componentOf(el)?.setInputs(JSON.parse(el.dataset.inputs));
  }
}

// A child the browser rendered is a bare shell: the server answers its HTML with the snapshot, then it mounts.
// Only the direct children are asked here; a grandchild is asked by its own parent's mount.
// The shells go at once: each child is its own exchange.
export function mountNewChildren(root, runtime) {
  const shells = [...root.querySelectorAll("[data-component]:not([data-snapshot])")]
    .filter((el) => ownerOf(el) === root && !requested.has(el));
  return Promise.all(shells.map((el) => mountShell(el, root.ownerDocument, runtime)));
}

async function mountShell(el, doc, runtime) {
  requested.add(el);
  const response = await runtime.send(() =>
    mountEnvelope({ view: runtime.viewToken(), path: pathOf(el), inputs: JSON.parse(el.dataset.inputs ?? "{}"), browser: browserInfo() }),
  );
  // The parent may have re-rendered while the answer was on the way: then the shell is gone.
  if (!el.isConnected) return;
  const template = doc.createElement("template");
  template.innerHTML = response.html;
  // Filled in place: the attributes the parent rendered and the clicks held on the shell stay with it.
  const fresh = template.content.firstElementChild;
  el.dataset.snapshot = fresh.dataset.snapshot;
  el.replaceChildren(...fresh.childNodes);
  await runtime.mount(el);
}

// An action is pending while the server answers; the answer is applied before the flag goes down.
export async function runAction(context, action, args, event) {
  context.scope.setPending(action, true);
  try {
    return await exchange(context, (params) => actionEnvelope({ ...params, action, args, event }));
  } finally {
    context.scope.setPending(action, false);
  }
}

// One exchange at a time per component: the next is built from the snapshot the previous answer brought,
// so two quick clicks do not both start from the same state and lose the first change.
function exchange(context, build) {
  const run = () => send(context, build);
  const next = (context.queue ?? Promise.resolve()).then(run, run);
  context.queue = next;
  return next;
}

// The view and the component are read when the envelope is built, so a retry sends the renewed ones.
// The changed values of the last envelope built are the ones the answer settles.
async function send(context, build) {
  let sent = {};
  const response = await context.runtime.send(() => {
    const params = requestParams(context);
    sent = params.changed;
    return build(params);
  });
  return applyResponse(response, context, sent);
}

function requestParams({ root, scope, runtime }) {
  return {
    view: runtime.viewToken(),
    path: pathOf(root),
    component: root.dataset.snapshot,
    changed: scope.changed(),
    browser: browserInfo(),
  };
}

export function applyResponse(response, { root, scope, runtime }, sent = {}) {
  runtime.setViewToken(response.view);
  if (response.component) root.dataset.snapshot = response.component;
  scope.settle(sent);
  scope.apply(response.states ?? {});
  replaceBlocks(root, response.blocks ?? {}, runtime);
  for (const { name, data } of response.events ?? []) {
    root.dispatchEvent(new CustomEvent(name, { detail: data, bubbles: true }));
  }
  if (response.browser) runtime.runCommands(response.browser);
  // A live child's new snapshot may carry other inputs, so its channels change: the stream follows them.
  runtime.syncLive?.();
  return response;
}

function replaceBlocks(root, blocks, runtime) {
  for (const [id, html] of Object.entries(blocks)) {
    for (const el of blocksOf(root, id)) {
      el.innerHTML = html;
      runtime.mount(el);
    }
  }
  if (Object.keys(blocks).length) runtime.hooks.sync(root, { owner: root, update: false });
}

function blocksOf(root, id) {
  return [...root.querySelectorAll("boto-block")].filter((el) => el.dataset.block === id && ownerOf(el) === root);
}

// A block is asked again when one of its deps changes; the first run is the render the page already has.
// The request waits a microtask: building it reads changed(), which must not track the effect.
function watchBlock(context, id, deps) {
  const { $ } = context.scope;
  let first = true;
  effect(() => {
    for (const name of deps) void $[name];
    if (first) {
      first = false;
      return;
    }
    queueMicrotask(() => exchange(context, (params) => blockEnvelope({ ...params, block: id })));
  });
}

// [(model)] of a child: when its model state changes, the parent's state it is bound to changes too. The write waits
// a microtask: setModel reads the parent's state, which must not be tracked by this effect, or a newer parent value
// would be overwritten by this older child one.
function watchModel(root, scope, runtime) {
  const name = root.dataset.modelName;
  if (!root.dataset.model || !name) return;
  let first = true;
  effect(() => {
    const json = scope.dehydrated(name);
    if (first) {
      first = false;
      return;
    }
    queueMicrotask(() => runtime.componentOf(ownerOf(root))?.scope.setModel(root.dataset.model, json));
  });
}

export function invokeHandler(context, el, handlerId, ev) {
  const { $ } = context.scope;
  const handler = context.module.handlers[handlerId];
  const event = eventData(ev);
  const locals = JSON.parse(el.dataset.locals ?? "{}");
  if (handler.assign) return batch(() => handler.assign($, event, locals));
  return runAction(context, handler.action, handler.args($, event, locals), handler.event && event);
}
