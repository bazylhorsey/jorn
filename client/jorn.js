// Jorn browser patcher.
//
// Applies Jorn's wire protocol (PROTOCOL.md) to the DOM and reports events
// back. No dependencies. The same file serves both modes:
//
//   - Server mode: patches arrive over a socket, events go back over it as
//     JSON. Only the event fields a handler asked for (`include`) are sent.
//   - Client mode: your Elm program runs in this page and talks to the
//     patcher through ports. Pass `raw: true` and handlers get the live event
//     object, so `include` isn't needed.
//
//   import { connect } from "./jorn.js";
//
//   const jorn = connect(document.getElementById("app"), {
//     send: (event) => socket.send(JSON.stringify(event)),
//   });
//   jorn.mount(tree);      // once
//   jorn.patch(patches);   // after every update, in order
//
// For an app built with Jorn.simple or Jorn.application, `start` does all of
// that for you when the program runs in the page, and `stream` does it when
// the program runs on a server (server/jorn.js). `defineServerComponent`
// does it for every <jorn-server-component> in the page.

const LIVE = {
  value: new Set(["input", "textarea", "select"]),
  checked: new Set(["input"]),
  selected: new Set(["option"]),
};

const XHTML = "http://www.w3.org/1999/xhtml";

// The version of the server mode messages in PROTOCOL.md.
const PROTOCOL = 1;

/**
 * Take over `container` and return the patcher for it. The container's
 * contents belong to Jorn from here on: its only child is the root node.
 * Whatever it holds before the first mount, like server-rendered HTML, is
 * adopted: kept where it fits the view and replaced where it doesn't.
 *
 * @param {Element} container
 * `effects` holds the functions Elm can call by name with `Effect.client`.
 *
 * `decide` is for hosts whose program runs in the same page. A handler made
 * with `Event.advanced` decides `preventDefault` and `stopPropagation` for
 * each event, so the patcher calls `decide` with the event before sending
 * it, and applies what comes back, which has to come back right away. Without
 * `decide`, as in server mode, only the handler's options apply.
 *
 * @param {{ send: (event: { path: number[], name: string, event: unknown }) => void, decide?: (event: { path: number[], name: string, event: unknown }) => { preventDefault?: boolean, stopPropagation?: boolean } | null | undefined, raw?: boolean, effects?: Record<string, (payload: unknown, context: { container: Element }) => void> }} options
 */
export function connect(container, { send, decide, raw = false, effects = {} } = {}) {
  if (!container || container.nodeType !== 1) {
    throw new TypeError("Jorn: connect needs a container element");
  }
  if (typeof send !== "function") {
    throw new TypeError("Jorn: connect needs a send function");
  }

  const doc = container.ownerDocument;
  const handlers = new WeakMap(); // element -> Map(event name -> options)
  const pristine = new Map(); // "namespace tag" -> untouched element, for property defaults
  const reported = new WeakMap(); // element -> { value: [...], checked: [...] } the user sent, not yet echoed
  const held = new WeakMap(); // element -> Map(event name -> debounce and throttle state)
  const rawHtml = new WeakSet(); // elements whose content is raw HTML, opaque to Jorn
  const assigned = new WeakMap(); // element -> Set of property names Jorn assigned
  let echoed = new Map(); // element -> { name: value } echoes skipped in the current batch
  let changing = false; // true while mount, patch or unmount is changing the DOM

  // ---- Building nodes ------------------------------------------------------

  function create(node) {
    if (typeof node.text === "string") return doc.createTextNode(node.text);

    const el = node.namespace
      ? doc.createElementNS(node.namespace, node.tag)
      : doc.createElement(node.tag);
    for (const [name, value] of Object.entries(node.attrs)) el.setAttribute(name, value);
    // Children before live state and properties, so a <select> has its
    // options by the time its value is set.
    if (typeof node.html === "string") {
      rawHtml.add(el);
      el.innerHTML = node.html;
    } else {
      for (const child of node.children) el.appendChild(create(child));
    }
    for (const name of Object.keys(LIVE)) if (Object.hasOwn(node.attrs, name)) syncLive(el, name);
    for (const [name, value] of Object.entries(node.props)) setProperty(el, name, value);
    for (const [name, options] of Object.entries(node.events)) setEvent(el, name, options);
    return el;
  }

  // `value`, `checked` and `selected` are sent as attributes so they show up
  // in server-rendered HTML. Once a user has typed or clicked, the attribute
  // no longer drives what's on screen, so mirror it onto the live property.
  function syncLive(el, name) {
    if (!isLive(el, name)) return;
    writeLive(el, name, name === "value" ? (el.getAttribute("value") ?? "") : el.hasAttribute(name));
  }

  function isLive(el, name) {
    return Object.hasOwn(LIVE, name) && el.namespaceURI === XHTML && LIVE[name].has(el.localName);
  }

  // Updates lag behind the user: by the time the update for "Ba" arrives
  // they may have typed "Baz". So remember what each element reported, and
  // treat an update matching one of those as an echo of the past rather than
  // an instruction. Anything else, like clearing a field, is applied.
  function writeLive(el, name, want) {
    // One change can arrive as two patches (an attribute and a property), so
    // an echo stays an echo for the rest of its batch.
    if (echoed.get(el)?.[name] === want) return;
    const pending = reported.get(el)?.[name];
    if (pending && pending.length) {
      const echo = pending.indexOf(want);
      if (echo !== -1) {
        pending.splice(0, echo + 1);
        echoed.set(el, { ...echoed.get(el), [name]: want });
        return;
      }
      pending.length = 0;
    }
    if (el[name] !== want) el[name] = want; // Leaves the caret alone when unchanged.
  }

  function remember(el) {
    for (const name of ["value", "checked"]) {
      if (!isLive(el, name)) continue;
      let byName = reported.get(el);
      if (!byName) reported.set(el, (byName = { value: [], checked: [] }));
      const pending = byName[name];
      if (pending[pending.length - 1] !== el[name]) pending.push(el[name]);
      if (pending.length > 64) pending.shift();
    }
  }

  function setProperty(el, name, value) {
    if (isPrototypeKey(name)) return;
    let names = assigned.get(el);
    if (!names) assigned.set(el, (names = new Set()));
    names.add(name);
    if (isLive(el, name)) writeLive(el, name, value);
    else el[name] = value;
  }

  // A removed property goes back to what a fresh element would have, unless
  // an attribute of the same name now says otherwise.
  function resetProperty(el, name) {
    if (isPrototypeKey(name)) return;
    assigned.get(el)?.delete(name);
    const fresh = el.localName.includes("-") ? null : defaultsFor(el);
    if (fresh && name in fresh) {
      const value = el.hasAttribute(name)
        ? typeof fresh[name] === "boolean" ? true : el.getAttribute(name)
        : fresh[name];
      setProperty(el, name, value);
      assigned.get(el)?.delete(name);
    } else {
      delete el[name];
      if (name in el) el[name] = undefined; // A setter on a custom element's prototype.
    }
  }

  function defaultsFor(el) {
    const key = `${el.namespaceURI} ${el.localName}`;
    let fresh = pristine.get(key);
    if (!fresh) {
      fresh = doc.createElementNS(el.namespaceURI, el.localName);
      pristine.set(key, fresh);
    }
    return fresh;
  }

  // ---- Adopting what's there ----------------------------------------------

  // A mount keeps the nodes the container already holds wherever they fit
  // the view, whether they came from server-rendered HTML, a static page or
  // an earlier mount, and makes whatever doesn't fit right. Nodes that are
  // kept keep their focus, selection, scroll position and anything the user
  // typed. The HTML can be anything: a node that doesn't fit is replaced, so
  // the result is always exactly what `create` would have built.

  // Make the children of `parent` into `children`.
  function adoptChildren(parent, children) {
    let at = parent.firstChild;
    for (let i = 0; i < children.length; i++) {
      const node = children[i];
      const isText = typeof node.text === "string";
      // Comments aren't Jorn's, and whitespace between elements is only
      // formatting, unless text belongs here.
      while (at && (!isTextOrElement(at) || (!isText && isBlank(at)))) at = drop(at);
      if (!at) {
        parent.appendChild(create(node));
        continue;
      }
      if (isText) {
        // The HTML parser joins adjacent text into one node, and makes no
        // node for empty text, so put them back.
        if (at.nodeType !== 3 || node.text === "") {
          parent.insertBefore(create(node), at);
          continue;
        }
        if (typeof children[i + 1]?.text === "string" && at.data.length > node.text.length && at.data.startsWith(node.text)) {
          at.splitText(node.text.length);
        }
      }
      at = adopt(at, node).nextSibling;
    }
    while (at) at = drop(at);
  }

  // Make `dom` into `node`, and return what's in its place now: `dom`, or a
  // new node if `dom` couldn't be kept.
  function adopt(dom, node) {
    if (typeof node.text === "string") {
      if (dom.nodeType !== 3) return replace(dom, node);
      if (dom.data !== node.text) dom.data = node.text;
      return dom;
    }
    const namespace = node.namespace || XHTML;
    const tag = namespace === XHTML ? node.tag.toLowerCase() : node.tag;
    if (dom.nodeType !== 1 || dom.namespaceURI !== namespace || dom.localName !== tag) return replace(dom, node);

    // Attributes. HTML elements' attribute names are case-insensitive.
    const html = namespace === XHTML;
    const wanted = new Set(Object.keys(node.attrs).map((name) => (html ? name.toLowerCase() : name)));
    const live = new Set();
    for (const { name } of [...dom.attributes]) {
      if (wanted.has(html ? name.toLowerCase() : name)) continue;
      dom.removeAttribute(name);
      live.add(name);
    }
    for (const [name, value] of Object.entries(node.attrs)) {
      if (attributeIs(dom, name, value)) continue;
      dom.setAttribute(name, value);
      live.add(name);
    }

    // Content.
    if (typeof node.html === "string") {
      rawHtml.add(dom);
      if (dom.innerHTML !== reparsed(dom, node.html)) dom.innerHTML = node.html;
    } else {
      rawHtml.delete(dom);
      // A textarea's value is its content in HTML, and an attribute in a view.
      if (!(html && tag === "textarea" && node.children.length === 0)) adoptChildren(dom, node.children);
    }

    // Live state only where the attribute changed, so what the user typed or
    // clicked before the app started stays. Then properties and handlers,
    // which HTML can't carry.
    for (const name of live) syncLive(dom, name);
    for (const name of [...(assigned.get(dom) ?? [])]) if (!Object.hasOwn(node.props, name)) resetProperty(dom, name);
    for (const [name, value] of Object.entries(node.props)) setProperty(dom, name, value);
    for (const name of [...(handlers.get(dom)?.keys() ?? [])]) if (!Object.hasOwn(node.events, name)) removeEvent(dom, name);
    for (const [name, options] of Object.entries(node.events)) setEvent(dom, name, options);
    return dom;
  }

  function replace(dom, node) {
    const fresh = create(node);
    dom.parentNode.replaceChild(fresh, dom);
    return fresh;
  }

  function drop(dom) {
    const next = dom.nextSibling;
    dom.parentNode.removeChild(dom);
    return next;
  }

  // A textarea's `value` attribute is its content in server-rendered HTML.
  function attributeIs(el, name, value) {
    if (el.getAttribute(name) === value) return true;
    return name === "value" && el.namespaceURI === XHTML && el.localName === "textarea" && !el.hasAttribute(name) && el.defaultValue === value;
  }

  // Raw HTML as the browser would serialize it in this element, to compare
  // with what's there without rewriting content that's the same.
  function reparsed(el, html) {
    const scratch = doc.createElementNS(el.namespaceURI, el.localName);
    scratch.innerHTML = html;
    return scratch.innerHTML;
  }

  // ---- Events --------------------------------------------------------------

  function setEvent(el, name, options) {
    let byName = handlers.get(el);
    if (!byName) handlers.set(el, (byName = new Map()));
    if (!byName.has(name)) el.addEventListener(name, listen);
    byName.set(name, options);
  }

  function removeEvent(el, name) {
    const byName = handlers.get(el);
    if (byName && byName.delete(name)) el.removeEventListener(name, listen);
    held.get(el)?.get(name)?.cancel();
    held.get(el)?.delete(name);
  }

  function listen(event) {
    const el = event.currentTarget;
    const options = handlers.get(el)?.get(event.type);
    if (!options) return;
    // Decided here and now: a server can't answer in time.
    if (options.preventDefault) event.preventDefault();
    if (options.stopPropagation) event.stopPropagation();
    // Events the page fires because of our own DOM changes, like the blur
    // Chrome sends when a patch removes the focused element, aren't the
    // user's doing. Mid-patch, their path points into a half-updated tree.
    if (changing) return;
    const path = pathOf(el);
    if (!path) return;
    remember(el);
    const payload = raw ? event : pick(event, options.include);
    if (options.include.includes("formFields")) {
      const fields = formFields(event);
      if (raw) event.formFields = fields;
      else payload.formFields = fields;
    }
    // An advanced handler decides for itself, on top of its options. Its
    // program is in this page, so it can answer before we return.
    if (options.advanced && decide) {
      const answer = decide({ path, name: event.type, event: payload });
      if (answer?.preventDefault === true) event.preventDefault();
      if (answer?.stopPropagation === true) event.stopPropagation();
    }
    if (options.debounce > 0 || options.throttle > 0) {
      limited(el, event.type, options, payload);
    } else {
      flushHeld();
      send({ path, name: event.type, event: payload });
    }
  }

  // Debounce and throttle hold events back here, so dropped ones never leave
  // the page. What's held is the latest event's payload, picked when it
  // fired. Its path is worked out when it's sent, so it fits the tree on
  // screen by then, and an element that's gone by then sends nothing.
  function limited(el, name, { debounce = 0, throttle = 0 }, payload) {
    let byName = held.get(el);
    if (!byName) held.set(el, (byName = new Map()));
    let limit = byName.get(name);
    if (!limit) byName.set(name, (limit = new Limit(el, name)));

    if (debounce > 0) {
      // Send the last one once they stop. With throttle too, don't hold
      // them back longer than that.
      limit.hold(payload);
      clearTimeout(limit.debounce);
      limit.debounce = setTimeout(() => limit.flush(), debounce);
      if (throttle > 0 && !limit.throttle) limit.throttle = setTimeout(() => limit.flush(), throttle);
    } else if (limit.throttle) {
      // Throttle on its own, mid-interval: keep the latest.
      limit.hold(payload);
    } else {
      // The first goes now. The latest one held during the interval goes
      // when it ends, and starts the next one.
      flushHeld();
      report(el, name, payload);
      const interval = () => {
        limit.throttle = setTimeout(() => {
          limit.throttle = null;
          if (!limit.waiting) return;
          limit.flush();
          interval();
        }, throttle);
      };
      interval();
    }
  }

  // Held events, in the order they last fired. They go before any event
  // that fires after them, so a submit never overtakes the debounced typing
  // that came before it.
  const holding = new Set();

  class Limit {
    constructor(el, name) {
      this.el = el;
      this.name = name;
      this.pending = undefined;
      this.waiting = false;
      this.debounce = null;
      this.throttle = null;
    }

    hold(payload) {
      this.pending = payload;
      this.waiting = true;
      holding.delete(this);
      holding.add(this);
    }

    flush() {
      const { waiting, pending } = this;
      this.cancel();
      if (waiting) report(this.el, this.name, pending);
    }

    cancel() {
      clearTimeout(this.debounce);
      clearTimeout(this.throttle);
      this.debounce = this.throttle = null;
      this.waiting = false;
      this.pending = undefined;
      holding.delete(this);
    }
  }

  function flushHeld() {
    for (const limit of [...holding]) limit.flush();
  }

  function report(el, name, payload) {
    const path = pathOf(el);
    if (path) send({ path, name, event: payload });
  }

  // Paths are computed when the event fires, so they're always correct for
  // the tree on screen, whatever patches have moved things around.
  function pathOf(node) {
    const path = [];
    while (node !== container.firstChild) {
      const parent = node.parentNode;
      if (!parent || parent === container) return null;
      path.push(Array.prototype.indexOf.call(parent.childNodes, node));
      node = parent;
    }
    return path.reverse();
  }

  // ---- Patches -------------------------------------------------------------

  function resolve(path) {
    let node = container.firstChild;
    // `item` rather than indexing, so a step can only ever reach a child. Raw
    // HTML is opaque: no path leads inside it.
    for (const index of path) {
      node = node && node.nodeType === 1 && !rawHtml.has(node) && Number.isInteger(index) ? node.childNodes.item(index) : undefined;
    }
    if (!node) throw new Error(`Jorn: no node at path [${path}]`);
    return node;
  }

  function elementAt(path) {
    const node = resolve(path);
    if (node.nodeType !== 1) throw new Error(`Jorn: expected an element at path [${path}]`);
    return node;
  }

  // An element whose children Jorn manages, as opposed to raw HTML.
  function parentAt(path) {
    const el = elementAt(path);
    if (rawHtml.has(el)) throw new Error(`Jorn: the element at path [${path}] holds raw HTML`);
    return el;
  }

  function childAt(el, index, path) {
    const child = Number.isInteger(index) ? el.childNodes.item(index) : null;
    if (!child) throw new Error(`Jorn: no child ${index} at path [${path}]`);
    return child;
  }

  function applyPatch(patch) {
    switch (patch.op) {
      case "replace": {
        const old = resolve(patch.path);
        old.parentNode.replaceChild(create(patch.node), old);
        break;
      }
      case "set-text": {
        const node = resolve(patch.path);
        if (node.nodeType !== 3) throw new Error(`Jorn: expected text at path [${patch.path}]`);
        node.data = patch.text;
        break;
      }
      case "set-html": {
        const el = elementAt(patch.path);
        if (!rawHtml.has(el)) throw new Error(`Jorn: expected raw HTML at path [${patch.path}]`);
        el.innerHTML = patch.html;
        break;
      }
      case "set-attr": {
        const el = elementAt(patch.path);
        el.setAttribute(patch.name, patch.value);
        syncLive(el, patch.name);
        break;
      }
      case "remove-attr": {
        const el = elementAt(patch.path);
        el.removeAttribute(patch.name);
        syncLive(el, patch.name);
        break;
      }
      case "set-prop":
        setProperty(elementAt(patch.path), patch.name, patch.value);
        break;
      case "remove-prop":
        resetProperty(elementAt(patch.path), patch.name);
        break;
      case "set-event":
        setEvent(elementAt(patch.path), patch.name, patch.options);
        break;
      case "remove-event":
        removeEvent(elementAt(patch.path), patch.name);
        break;
      case "append": {
        const el = parentAt(patch.path);
        const fragment = doc.createDocumentFragment();
        for (const node of patch.nodes) fragment.appendChild(create(node));
        el.appendChild(fragment);
        break;
      }
      case "truncate": {
        const el = parentAt(patch.path);
        while (el.childNodes.length > patch.length) el.removeChild(el.lastChild);
        break;
      }
      case "insert": {
        const el = parentAt(patch.path);
        if (patch.index < 0 || patch.index > el.childNodes.length) throw new Error(`Jorn: no index ${patch.index} at path [${patch.path}]`);
        el.insertBefore(create(patch.node), el.childNodes[patch.index] ?? null);
        break;
      }
      case "move": {
        const el = parentAt(patch.path);
        const child = childAt(el, patch.from, patch.path);
        // `to` counts siblings with the child already taken out.
        if (patch.to < 0 || patch.to >= el.childNodes.length) throw new Error(`Jorn: no index ${patch.to} at path [${patch.path}]`);
        const before = el.childNodes[patch.to < patch.from ? patch.to : patch.to + 1] ?? null;
        // moveBefore keeps focus, selection and running animations where
        // insertBefore would reset them. Older browsers fall back.
        if (typeof el.moveBefore === "function") el.moveBefore(child, before);
        else el.insertBefore(child, before);
        break;
      }
      case "remove": {
        const el = parentAt(patch.path);
        el.removeChild(childAt(el, patch.index, patch.path));
        break;
      }
      default:
        throw new Error(`Jorn: unknown patch op ${JSON.stringify(patch.op)}`);
    }
  }

  // ---- Instructions --------------------------------------------------------

  function byId(id) {
    const root = container.getRootNode();
    const found = typeof root.getElementById === "function" ? root.getElementById(id) : doc.getElementById(id);
    if (!found) console.warn(`Jorn: no element with id ${JSON.stringify(id)}`);
    return found;
  }

  function runInstruction(instruction) {
    switch (instruction.effect) {
      case "focus":
        byId(instruction.id)?.focus();
        break;
      case "blur":
        byId(instruction.id)?.blur();
        break;
      case "scroll-into-view":
        byId(instruction.id)?.scrollIntoView?.();
        break;
      case "event": {
        const CustomEvent = doc.defaultView.CustomEvent;
        container.dispatchEvent(new CustomEvent(instruction.name, { detail: instruction.detail, bubbles: true, composed: true }));
        break;
      }
      case "client": {
        const effect = Object.hasOwn(effects, instruction.name) ? effects[instruction.name] : undefined;
        if (typeof effect === "function") effect(instruction.payload, { container });
        else console.warn(`Jorn: no client effect called ${JSON.stringify(instruction.name)}`);
        break;
      }
      default:
        throw new Error(`Jorn: unknown effect ${JSON.stringify(instruction.effect)}`);
    }
  }

  return {
    /**
     * Render a whole tree. The nodes the container already holds are kept
     * where they fit, so server-rendered HTML, or an earlier mount, comes to
     * life without being rebuilt, and the rest is replaced.
     */
    mount(node) {
      changing = true;
      try {
        adoptChildren(container, [node]);
      } finally {
        changing = false;
      }
    },

    /** Apply a list of patches, strictly in order. */
    patch(patches) {
      echoed = new Map();
      changing = true;
      try {
        for (const patch of patches) applyPatch(patch);
      } finally {
        changing = false;
        echoed = new Map();
      }
    },

    /** Run patcher instructions from Jorn.Effect, in order, after patching. */
    run(instructions) {
      for (const instruction of instructions) runInstruction(instruction);
    },

    /** The DOM node at a path, or `null`. Handy in tests. */
    nodeAt(path) {
      try {
        return resolve(path);
      } catch {
        return null;
      }
    },

    /** Empty the container and stop reporting its events. */
    unmount() {
      changing = true;
      try {
        container.replaceChildren();
      } finally {
        changing = false;
      }
    },
  };
}

/**
 * Start a compiled Jorn program (`Jorn.simple` or `Jorn.application`) in
 * `container`, in client mode: the program runs in this page.
 *
 *   import { start } from "./jorn.js";
 *
 *   const app = start(Elm.Main, document.getElementById("app"), {
 *     flags,                                   // whatever your init expects
 *     effects: { copy: (text) => ... },        // for Effect.client
 *   });
 *   app.ports.notify.send("Saved");            // the program's own ports
 *   app.shutdown();                            // stop and empty the container
 *
 * The program has to declare ports called `toJorn` and `fromJorn`. If yours
 * are named differently, pass `ports: { toJorn: "...", fromJorn: "..." }`.
 * Any other ports it declares are the page's, in `ports`, as they would be
 * from `Elm.Main.init`.
 *
 * @param {{ init: (options: { flags?: unknown }) => { ports: Record<string, any> } }} program
 * @param {Element} container
 * @param {{ flags?: unknown, effects?: Record<string, Function>, ports?: { toJorn?: string, fromJorn?: string } }} options
 * @returns {{ ports: Record<string, any>, shutdown: () => void }}
 */
export function start(program, container, { flags, effects = {}, ports = {} } = {}) {
  const { toJorn = "toJorn", fromJorn = "fromJorn" } = ports;
  const app = program.init(flags === undefined ? {} : { flags });
  const out = app.ports?.[toJorn];
  const into = app.ports?.[fromJorn];
  if (!out?.subscribe || !into?.send) {
    throw new TypeError(`Jorn: start needs a program with ports called ${toJorn} and ${fromJorn}`);
  }

  // An advanced handler's answer has to be back before its listener
  // returns. A command from the program can't promise that: after each batch
  // of commands, a port waits for the event loop before handing over the
  // next. But `send` runs the program's update before it returns, so the
  // program answers by reading the fields of `reply` that mean yes.
  function decide(event) {
    const answer = { preventDefault: false, stopPropagation: false };
    const reply = {
      get preventDefault() {
        return (answer.preventDefault = true);
      },
      get stopPropagation() {
        return (answer.stopPropagation = true);
      },
    };
    into.send({ decide: event, reply, seen });
    return answer;
  }

  // The last message from the program that's on the page. Events say which
  // view they came from, so they reach the handlers the page showed.
  let seen = 0;
  const jorn = connect(container, { send: (event) => into.send({ event, seen }), decide, raw: true, effects });
  const view = container.ownerDocument.defaultView;
  const routes = router(container, (message) => running && into.send(message));
  // One render per animation frame, however many messages arrive before it.
  const nextFrame =
    typeof view?.requestAnimationFrame === "function"
      ? (callback) => view.requestAnimationFrame(callback)
      : (callback) => setTimeout(callback, 0);
  let running = true;

  function receive(message) {
    if (!running) return;
    // Instructions can cause events, which belong to the view they run on.
    if (Number.isInteger(message.seq)) seen = message.seq;
    draw(jorn, routes, message, () => into.send({ painted: true }));
    if (message.frame) nextFrame(() => running && into.send({ frame: true }));
    if (message.error) console.warn(`Jorn: ${message.error}`);
  }
  out.subscribe(receive);
  // An app with URL routing starts once it knows where the page is.
  if (view) into.send({ url: view.location.href });

  return {
    /**
     * The program's other ports, by name: `send` into the ones it subscribes
     * to, and `subscribe` to the ones it sends on. Elm leaves out ports the
     * program never uses.
     */
    ports: otherPorts(app.ports, toJorn, fromJorn),

    /** Stop the program and empty the container. Its ports go quiet. */
    shutdown() {
      if (!running) return;
      running = false;
      routes.follow(false);
      out.unsubscribe(receive);
      into.send({ shutdown: true });
      jorn.unmount();
    },
  };
}

/**
 * Show a Jorn program that runs on a server in `container`, in server mode:
 * the program runs in `server/jorn.js`, and this page applies its patches and
 * sends back events over a websocket.
 *
 *   import { stream } from "./jorn.js";
 *
 *   const app = stream(document.getElementById("app"), "/app", {
 *     flags,                                   // sent to the server, untrusted there
 *     effects: { copy: (text) => ... },        // for Effect.client
 *   });
 *   app.close();                               // disconnect and empty the container
 *
 * A relative `url` is resolved against the page's address, and `http` and
 * `https` become `ws` and `wss`. `csrfToken` goes to the server with
 * `flags`, for its `authorize` check. `flags` can be a function, called each
 * time the page connects, so a fresh session after a reconnect starts from
 * what's current. The page's own address goes to the server too, for apps
 * with URL routing.
 *
 * If the connection drops, the page reconnects, backing off up to five
 * seconds between tries, and picks up its session where it left off.
 * `heartbeat` is how often, in milliseconds, it checks that the server is
 * still there. The container's `data-jorn-connection` attribute says how
 * it's going: `connecting`, `open`, `reconnecting` or `closed`.
 *
 * @param {Element} container
 * @param {string | URL} url
 * @param {{ flags?: unknown | (() => unknown), csrfToken?: string, effects?: Record<string, Function>, heartbeat?: number }} options
 */
export function stream(container, url, { flags, csrfToken, effects = {}, heartbeat = 30_000 } = {}) {
  const view = container?.ownerDocument?.defaultView;
  const Socket = view?.WebSocket ?? globalThis.WebSocket;
  if (typeof Socket !== "function") {
    throw new TypeError("Jorn: stream needs a browser with WebSocket");
  }
  const address = new URL(url, view?.location?.href);
  if (address.protocol === "http:") address.protocol = "ws:";
  if (address.protocol === "https:") address.protocol = "wss:";

  let running = true;
  let socket = null;
  let session = null; // The server's name for this page's session, to resume it.
  let seen = 0; // The last message applied, so the server knows what was missed.
  let lost = false; // A patch didn't fit, so ignore patches until a new mount.
  let attempt = 0;
  let retry = null;
  let pulse = null;
  let heard = true;
  let pinged = false;

  const post = (message) => {
    if (running && socket?.readyState === socket?.OPEN) socket.send(JSON.stringify(message));
  };
  const jorn = connect(container, { send: (event) => post({ event, seen }), effects });
  const routes = router(container, post);

  // For CSS: connecting, open, reconnecting or closed.
  const status = (state) => container.setAttribute("data-jorn-connection", state);

  function open() {
    status(attempt ? "reconnecting" : "connecting");
    const current = (socket = new Socket(address.href));
    current.addEventListener("open", () => {
      post({
        join: { protocol: PROTOCOL, flags: typeof flags === "function" ? flags() : flags, csrfToken, session: session ?? undefined, seen, url: view?.location?.href },
      });
      status("open");
      attempt = 0;
      heard = true;
      pinged = false;
      clearInterval(pulse);
      // The server can die without closing the socket. A page that has heard
      // nothing for a while asks, and one that gets no answer starts over.
      pulse = setInterval(() => {
        if (heard) {
          heard = false;
        } else if (!pinged) {
          pinged = true;
          post({ ping: true });
        } else {
          drop(current, "the server stopped answering");
        }
      }, heartbeat);
    });
    current.addEventListener("message", ({ data }) => {
      if (!running || current !== socket) return;
      heard = true;
      pinged = false;
      let message;
      try {
        message = JSON.parse(data);
      } catch {
        console.warn("Jorn: the server sent something that isn't JSON");
        return;
      }
      receive(message);
    });
    current.addEventListener("close", ({ code, reason }) => {
      if (current !== socket) return;
      // Refusals won't go differently next time.
      if (code === 1002 || code === 1007 || code === 1008) {
        console.warn(`Jorn: the server turned this page away (${code}${reason ? `: ${reason}` : ""})`);
        stop("closed");
        return;
      }
      drop(current, `the connection closed (${code})`);
    });
  }

  function receive(message) {
    if (message.session !== undefined) {
      // A new session: whatever came before is someone else's.
      if (message.session !== session) seen = 0;
      session = message.session;
      return;
    }
    if (Number.isInteger(message.seq)) {
      if (message.seq <= seen) return;
      seen = message.seq;
    }
    if (message.mount) lost = false;
    else if (lost) return;
    try {
      draw(jorn, routes, message, () => post({ painted: true }));
    } catch (error) {
      // The page and the server disagree about what's on screen.
      console.warn(`Jorn: ${error.message}. Asking the server for the whole view.`);
      lost = true;
      post({ remount: true });
    }
  }

  // Reconnect, sooner at first and then backing off, with some jitter so a
  // restarted server isn't hit by every page at once.
  function drop(dead, why) {
    if (!running || dead !== socket) return;
    socket = null;
    clearInterval(pulse);
    try {
      dead.close();
    } catch {
      // Already gone.
    }
    const delay = Math.min(5000, 100 * 2 ** attempt) * (0.5 + Math.random() / 2);
    attempt++;
    status("reconnecting");
    if (attempt === 1) console.warn(`Jorn: ${why}, reconnecting`);
    retry = setTimeout(open, delay);
  }

  function stop(state) {
    running = false;
    routes.follow(false);
    clearInterval(pulse);
    clearTimeout(retry);
    status(state);
  }

  open();

  return {
    /** Disconnect, ending the session, and empty the container. */
    close() {
      if (!running) return;
      const last = socket;
      stop("closed");
      last?.close(1000);
      jorn.unmount();
    },
  };
}

/**
 * Define `<jorn-server-component>`, the element `Jorn.ServerComponent.element`
 * makes, so that a page can hold server components:
 *
 *   <jorn-server-component route="/chat"></jorn-server-component>
 *
 * Each one streams the component at its `route` into itself while it's in
 * the document, sending its `flags` attribute (JSON) and `csrf-token`
 * attribute when it connects. Moving it keeps the connection. `effects` are
 * the functions every component's `Effect.client` can call.
 *
 * Changing `route`, `flags` or `csrf-token` reconnects, which starts a new
 * session. Only the first call defines the element, so call it before
 * anything else does if you have effects to give it.
 *
 * @param {{ effects?: Record<string, Function>, window?: Window }} options
 */
export function defineServerComponent({ effects = {}, window = globalThis } = {}) {
  const registry = window.customElements;
  if (!registry) throw new TypeError("Jorn: defineServerComponent needs a browser with custom elements");
  if (registry.get("jorn-server-component")) return;

  registry.define(
    "jorn-server-component",
    class extends window.HTMLElement {
      static observedAttributes = ["route", "flags", "csrf-token"];
      #app = null;

      connectedCallback() {
        if (!this.#app) this.#open();
      }

      // Moving an element without moveBefore removes it and adds it back
      // straight away, so only close if it's still gone after this task.
      disconnectedCallback() {
        queueMicrotask(() => {
          if (!this.isConnected) this.#close();
        });
      }

      attributeChangedCallback(name, before, after) {
        if (before !== after && this.#app) {
          this.#close();
          this.#open();
        }
      }

      #open() {
        const route = this.getAttribute("route");
        if (route === null) {
          console.warn("Jorn: a <jorn-server-component> needs a route");
          return;
        }
        let flags;
        const json = this.getAttribute("flags");
        if (json !== null) {
          try {
            flags = JSON.parse(json);
          } catch {
            console.warn("Jorn: a <jorn-server-component>'s flags aren't JSON");
          }
        }
        this.#app = stream(this, route, { flags, csrfToken: this.getAttribute("csrf-token") ?? undefined, effects });
      }

      #close() {
        this.#app?.close();
        this.#app = null;
      }
    },
  );
}

// What both modes do with a message from the program: mount it, or apply
// its patches and then its instructions, and say so if it asked. A program
// with URL routing also sets the title and changes the address.
function draw(jorn, routes, message, painted) {
  if (message.mount) {
    jorn.mount(message.mount);
    routes.follow(message.routing === true);
  }
  if (message.patches) {
    jorn.patch(message.patches);
    jorn.run(message.instructions ?? []);
  }
  if (typeof message.title === "string") routes.title(message.title);
  if ((message.mount || message.patches) && message.painted) painted();
  if (message.navigate) routes.navigate(message.navigate);
}

// The page's side of URL routing, for apps made with
// Jorn.Navigation.application. Once the program says it routes, clicks on
// links in the container and the browser's back and forward buttons become
// messages, and the program's navigation changes the address. The page
// reports every change of address, so the URL the program sees is always the
// browser's.
function router(container, send) {
  const doc = container.ownerDocument;
  const view = doc.defaultView;
  let following = false;

  const report = () => send({ url: view.location.href });

  // The clicks a browser would follow in this tab, like elm/browser: not
  // with a modifier key, not to another frame or a download, and not ones a
  // handler already took care of.
  function click(event) {
    if (event.defaultPrevented || event.button !== 0) return;
    if (event.ctrlKey || event.metaKey || event.shiftKey || event.altKey) return;
    const link = event.target?.closest?.("a[href]");
    if (!link || !container.contains(link)) return;
    if (link.getAttribute("target") || link.hasAttribute("download")) return;
    // A server component inside the app has links of its own.
    for (let node = link.parentNode; node && node !== container; node = node.parentNode) {
      if (node.localName === "jorn-server-component") return;
    }
    event.preventDefault();
    const href = link.getAttribute("href");
    let absolute = href;
    try {
      absolute = new URL(href, link.baseURI).href;
    } catch {
      // The program decides what to do with an address it can't read.
    }
    send({ link: absolute });
  }

  return {
    /** Follow links and history for the program, or stop. */
    follow(yes) {
      if (yes === following || !view) return;
      following = yes;
      if (yes) {
        container.addEventListener("click", click);
        view.addEventListener("popstate", report);
      } else {
        container.removeEventListener("click", click);
        view.removeEventListener("popstate", report);
      }
    },

    title(text) {
      doc.title = text;
    },

    navigate({ push, replace, go, load, reload }) {
      try {
        if (typeof push === "string") {
          view.history.pushState(null, "", push);
          report();
        } else if (typeof replace === "string") {
          view.history.replaceState(null, "", replace);
          report();
        } else if (Number.isInteger(go)) {
          // popstate reports where it lands.
          view.history.go(go);
        } else if (typeof load === "string") {
          view.location.assign(load);
        } else if (typeof reload === "boolean") {
          view.location.reload(reload);
        }
      } catch (error) {
        // pushState refuses an address on another site.
        console.warn(`Jorn: couldn't change the address: ${error.message}`);
      }
    },
  };
}

// A program's ports apart from the two Jorn talks to it on.
function otherPorts(ports, toJorn, fromJorn) {
  return Object.fromEntries(Object.entries(ports).filter(([name]) => name !== toJorn && name !== fromJorn));
}

// Copy the requested dotted fields (like "target.value") off an event into
// plain JSON, keeping their nesting.
function pick(event, include) {
  const out = {};
  for (const dotted of include) {
    const keys = dotted.split(".");
    if (keys.some(isPrototypeKey)) continue;
    let value = event;
    for (const key of keys) {
      value = value == null ? undefined : value[key];
    }
    if (value === undefined || typeof value === "function") continue;

    let target = out;
    for (const key of keys.slice(0, -1)) {
      if (typeof target[key] !== "object" || target[key] === null) target[key] = {};
      target = target[key];
    }
    target[keys[keys.length - 1]] = toJson(value);
  }
  return out;
}

// Property names and event fields come off the wire. These would lead to an
// object's prototype instead of one of its own fields, so they're ignored.
// The fields the event's form would submit, as [name, value] pairs, with the
// button that submitted it. Files can't be sent as text, so they're left out.
function formFields(event) {
  const target = event.target;
  const form = target?.nodeName === "FORM" ? target : target?.form;
  if (!form) return [];
  const FormDataOf = form.ownerDocument.defaultView?.FormData ?? globalThis.FormData;
  const data = new FormDataOf(form);
  const submitter = event.submitter;
  if (submitter?.name && submitter.form === form) data.append(submitter.name, submitter.value);
  const fields = [];
  for (const [name, value] of data) if (typeof value === "string") fields.push([name, value]);
  return fields;
}

function isTextOrElement(node) {
  return node.nodeType === 1 || node.nodeType === 3;
}

function isBlank(node) {
  return node.nodeType === 3 && !/[^ \t\n\f\r]/.test(node.data);
}

function isPrototypeKey(key) {
  return key === "__proto__" || key === "constructor" || key === "prototype";
}

function toJson(value) {
  if (value === null || typeof value !== "object") return value;
  try {
    return JSON.parse(JSON.stringify(value));
  } catch {
    return null;
  }
}
