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
// A component made with Jorn.component runs in client mode in every element
// `register` defines, with its view in the element's shadow root.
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
// the program runs on a server (server/jorn.ts). `defineServerComponent`
// does it for every <jorn-server-component> in the page, and `register` for
// every element of a component.
//
// This file is TypeScript that only adds types, so a browser can load it
// with the types taken out, as `jorn build` does, and Node can run it as it
// is.

// ---- The wire protocol -------------------------------------------------------
//
// The messages in PROTOCOL.md, named like their Elm counterparts.

/** Where a node is: child indices from the root, which is `[]`. */
export type Path = number[];

/** How the page listens for an event. Elm's `Vdom.EventOptions`. */
export type EventOptions = {
  /** Left out when false. */
  preventDefault?: boolean;
  /** Left out when false. */
  stopPropagation?: boolean;
  /** The dotted event fields to send, like `"target.value"`. Left out when there are none. */
  include?: string[];
  /** Milliseconds. Left out when not used. */
  debounce?: number;
  /** Milliseconds. Left out when not used. */
  throttle?: number;
  /** Made with `Event.advanced`. Left out when not. */
  advanced?: boolean;
};

/** A text node. */
export type NodeText = { text: string };

/** An element. Every field but `tag` is left out when it's empty. */
export type NodeElement = {
  tag: string;
  /** Left out, or `""`, for HTML. */
  namespace?: string;
  attrs?: Record<string, string>;
  props?: Record<string, unknown>;
  events?: Record<string, EventOptions>;
  /** Left out when there are none, and when the element holds `html`. */
  children?: Node[];
  /** Only for an element made with `Element.unsafeRawHtml`, in place of `children`. */
  html?: string;
};

/** A node of a view, as the page builds it. Elm's `Vdom.Node`. */
export type Node = NodeText | NodeElement;

/** One change to the page's tree. Elm's `Patch.Patch`. */
export type Patch =
  | { op: "replace"; path: Path; node: Node }
  | { op: "set-text"; path: Path; text: string }
  | { op: "set-html"; path: Path; html: string }
  | { op: "set-attr"; path: Path; name: string; value: string }
  | { op: "remove-attr"; path: Path; name: string }
  | { op: "set-prop"; path: Path; name: string; value: unknown }
  | { op: "remove-prop"; path: Path; name: string }
  | { op: "set-event"; path: Path; name: string; options: EventOptions }
  | { op: "remove-event"; path: Path; name: string }
  | { op: "append"; path: Path; nodes: Node[] }
  | { op: "truncate"; path: Path; length: number }
  | { op: "insert"; path: Path; index: number; node: Node }
  | { op: "move"; path: Path; from: number; to: number }
  | { op: "remove"; path: Path; index: number };

/** An effect that touches the page, run right after the patches it came with. */
export type Instruction =
  | { effect: "focus"; id: string }
  | { effect: "blur"; id: string }
  | { effect: "scroll-into-view"; id: string }
  | { effect: "event"; name: string; detail: unknown }
  | { effect: "client"; name: string; payload: unknown }
  | { effect: "call"; id: number; name: string; payload: unknown }
  | { effect: "provide"; key: string; value: unknown }
  | { effect: "subscribe"; key: string }
  | { effect: "unsubscribe"; key: string }
  | { effect: "form-value"; value: string | null }
  | { effect: "state"; name: string; on: boolean };

/**
 * What a component made with `Jorn.component` listens for, and how its
 * element is made. Elm's `Component.describe`.
 */
export type Description = {
  attributes: string[];
  properties: string[];
  formAssociated: boolean;
  openShadowRoot: boolean;
  delegatesFocus: boolean;
  adoptStyles: boolean;
};

/** Every context a program provides, and every key it subscribes to. */
export type Contexts = { provide: Record<string, unknown>; subscribe: string[] };

/**
 * What became of an `Effect.call`, numbered like the call: what the function
 * gave back, as JSON, the message of the error it threw or its promise
 * rejected with, or no function by that name.
 */
export type Answer = { call: number; value: unknown } | { call: number; error: string } | { call: number; missing: true };

/** How a program with URL routing changes the address. */
export type Navigate = { push: string } | { replace: string } | { go: number } | { load: string } | { reload: boolean };

/** An event the page reports: where it fired, its name and its fields. Elm's `Event.Incoming`. */
export type Incoming = { path: Path; name: string; event: Record<string, unknown> };

/** What an advanced handler decided for one event. */
export type Decision = { preventDefault?: boolean; stopPropagation?: boolean };

/**
 * The first view, or the whole view again. A component's says what its
 * element passes on, and `contexts` is all of the program's, left out when
 * there are none.
 */
export type Mount = { seq: number; mount: Node; painted?: boolean; routing?: boolean; title?: string; component?: Description; contexts?: Contexts };

/** What changed since the last view, and the effects that go with it. */
export type Patches = { seq: number; patches: Patch[]; instructions?: Instruction[]; painted?: boolean; title?: string };

/** A change of address. */
export type Navigation = { seq: number; navigate: Navigate };

/** What a page catching up after a reconnect gets sent first. */
export type Resumed = { messages: (Mount | Patches | Navigation)[]; remounted: boolean };

/** A message from the program, on its `toJorn` port. */
export type FromProgram =
  | Mount
  | Patches
  | Navigation
  | { frame: true }
  | { html: string; title?: string }
  | { resumed: Resumed }
  | { component: Description | null }
  | { error: string }
  | { handled: number }
  | { pong: true };

/** What a component's element reports about itself. */
export type FromElement =
  | { attribute: { name: string; value: string | null } }
  | { property: { name: string; value: unknown } }
  | { lifecycle: "connect" | "disconnect" | "adopt" }
  | { formReset: true }
  | { formRestore: string }
  | { formAutofill: string }
  | { formDisabled: boolean };

/** The value of a context the program subscribed to. */
export type ContextValue = { context: { key: string; value: unknown } };

/** A message to the program, on its `fromJorn` port. */
export type ToProgram =
  | { url: string }
  | { event: Incoming; seen?: number; field?: number }
  | { decide: Incoming; seen: number; reply: Decision }
  | { link: string }
  | { frame: true }
  | { painted: true }
  | { remount: true; seen?: number }
  | Answer
  | ContextValue
  | FromElement
  | { describe: true }
  | { html: true }
  | { keep: number }
  | { resume: number }
  | { ping: true }
  | { redraw: true }
  | { shutdown: true };

/** What a page sends first in server mode. Everything but `protocol` is optional. */
export type Join = { protocol: number; flags?: unknown; csrfToken?: string; session?: string; seen?: number; url?: string };

/** A message from the page to the server. */
export type FromPage =
  | { join: Join }
  | { event: Incoming; seen: number; field?: number }
  | { painted: true }
  | { remount: true; seen: number }
  | Answer
  | ContextValue
  | { attribute: { name: string; value: string | null } }
  | { property: { name: string; value: unknown } }
  | { url: string }
  | { link: string }
  | { ping: true }
  | { bye: true }; // Over HTTP, where closing a connection says nothing.

/** A message from the server to the page. */
export type ToPage = Mount | Patches | Navigation | { session: string } | { handled: number } | { pong: true };

// ---- Programs ----------------------------------------------------------------

/**
 * One of a compiled program's ports. Elm gives a port the program
 * subscribes to `send`, and a port it sends on `subscribe` and
 * `unsubscribe`.
 */
export type Port = {
  send(value: unknown): void;
  subscribe<T = unknown>(callback: (value: T) => void): void;
  unsubscribe<T = unknown>(callback: (value: T) => void): void;
};

/** A program's ports, by name. */
export type Ports = Record<string, Port>;

/**
 * A compiled Elm program, like `Elm.Main`. A Jorn program starts on a node,
 * which it draws over in a page, and takes its flags in a pair: what the
 * page or the server says about where it runs (`Details`), then its own.
 */
export type Program = { init(options?: { flags?: unknown; node?: unknown }): { ports?: Ports } };

/**
 * Where a Jorn program runs, as the page or the server tells it at the
 * start. `direct` means in this page, drawing its own views: otherwise it
 * sends patches. `url` is the page's address, and `early` is what a
 * component's element reported before its program started.
 */
export type Details = { direct?: boolean; strict?: boolean; url?: string; early?: ToProgram[] };

/**
 * What a program that doesn't draw starts on: an empty text node, which is
 * what such a program's view always is, so nothing is ever drawn on it.
 */
// Instructions that don't need the program's drawing to have happened.
const UNDRAWN = new Set(["form-value", "state", "provide", "subscribe", "unsubscribe"]);

const NOWHERE = Object.freeze({ nodeType: 3, textContent: "" });

/**
 * A function the program can call by name with `Effect.client` or
 * `Effect.call`. `payload` is the JSON value the program sent. What it
 * returns, or what its promise resolves to, is the answer to `Effect.call`.
 * `container` is the element the app is in: for a component, its element.
 */
// eslint-disable-next-line @typescript-eslint/no-explicit-any
export type ClientEffect = (payload: any, context: { container: Element }) => unknown;

/** The patcher `connect` gives back for a container. */
export type Patcher = {
  mount(node: Node): void;
  patch(patches: Patch[]): void;
  run(instructions: Instruction[]): void;
  contexts(contexts: Contexts): void;
  connected(yes: boolean): void;
  handled(field: number): void;
  nodeAt(path: Path): ChildNode | null;
  unmount(): void;
};

const LIVE: Record<string, Set<string>> = {
  value: new Set(["input", "textarea", "select"]),
  checked: new Set(["input"]),
  selected: new Set(["option"]),
};

const XHTML = "http://www.w3.org/1999/xhtml";
const SVG = "http://www.w3.org/2000/svg";

// The version of the server mode messages in PROTOCOL.md.
const PROTOCOL = 2;

// What a node or an event's options leave out when it's empty.
const NONE: Readonly<Record<string, never>> = Object.freeze({});
const NO_FIELDS: readonly string[] = Object.freeze([]);

// What the live state of a field was when the page reported it.
type Reported = { value: unknown[]; checked: unknown[] };

// An element's properties, which the view can set by any name.
type Properties = Record<string, unknown>;

const properties = (el: Element) => el as unknown as Properties;

/**
 * Take over `container` and return the patcher for it. The container's
 * contents belong to Jorn from here on: its only child is the root node.
 * Whatever it holds before the first mount, like server-rendered HTML, is
 * adopted: kept where it fits the view and replaced where it doesn't. The
 * container can be a shadow root, whose host is then the element the app is
 * in: events come from it, and contexts are asked for from it.
 *
 * `effects` holds the functions Elm can call by name with `Effect.client`
 * and `Effect.call`. `answer` takes the answers to `Effect.call`, for the
 * program: without it, those functions still run, and their answers are
 * dropped. `context` takes the values of the contexts the program subscribes
 * to. `internals` are the host's, for a component's form value and states,
 * and `forms` is false for a host that takes no part in forms, like a
 * `<jorn-server-component>`, which ignores form values.
 *
 * `decide` is for hosts whose program runs in the same page. A handler made
 * with `Event.advanced` decides `preventDefault` and `stopPropagation` for
 * each event, so the patcher calls `decide` with the event before sending
 * it, and applies what comes back, which has to come back right away. Without
 * `decide`, as in server mode, only the handler's options apply.
 *
 * `send` gets a number with each event from a form field, counting up. Once
 * the program has handled that event and its view since is on the page, call
 * `handled` with the number, and a field whose change the program turned
 * down shows what the view says again, as with elm/html.
 */
export function connect(
  container: Element | ShadowRoot,
  {
    send,
    decide,
    raw = false,
    effects = {},
    answer = () => {},
    context = () => {},
    internals,
    forms = true,
  }: {
    send: (event: Incoming, field?: number) => void;
    decide?: (event: Incoming) => Decision | null | undefined;
    raw?: boolean;
    effects?: Record<string, ClientEffect>;
    answer?: (answer: Answer) => void;
    context?: (value: ContextValue) => void;
    internals?: ElementInternals;
    forms?: boolean;
  },
): Patcher {
  if (!container || (container.nodeType !== 1 && !isShadowRoot(container))) {
    throw new TypeError("Jorn: connect needs a container element or shadow root");
  }
  if (typeof send !== "function") {
    throw new TypeError("Jorn: connect needs a send function");
  }

  const host: Element = isShadowRoot(container) ? container.host : container;
  const doc = host.ownerDocument;
  const handlers = new WeakMap<Element, Map<string, EventOptions>>();
  const pristine = new Map<string, Element>(); // "namespace tag" -> untouched element, for property defaults
  const reported = new WeakMap<Element, Reported>(); // what the user sent, not yet echoed
  const held = new WeakMap<Element, Map<string, Limit>>(); // debounce and throttle state, by event name
  const rawHtml = new WeakSet<Element>(); // elements whose content is raw HTML, opaque to Jorn
  const assigned = new WeakMap<Element, Set<string>>(); // property names Jorn assigned
  const wanted = new WeakMap<Element, Properties>(); // the live state the view sets as properties, like checked: false
  const unsettled = new Map<Element, number>(); // fields with events the program hasn't handled, and the last one's number
  let fieldEvents = 0;
  let echoed = new Map<Element, Record<string, unknown>>(); // echoes skipped in the current batch
  let changing = false; // true while mount, patch or unmount is changing the DOM

  // Nodes something else put among Jorn's, like a browser extension's or a
  // widget's, and the elements they're in. Paths count only Jorn's nodes, so
  // events and patches still find the right ones. A whole view clears them out.
  const foreign = new WeakSet<object>();
  const mixed = new WeakSet<object>();
  // The nodes Jorn puts on the page in the change under way, to tell them
  // from anything something else adds meanwhile.
  const placed = new Set<object>();
  const Observer = doc.defaultView?.MutationObserver;
  const observer = typeof Observer === "function" ? new Observer(notice) : null;
  let observing = false;

  // ---- Building nodes ------------------------------------------------------

  function create(node: Node): Text | Element {
    if ("text" in node) return doc.createTextNode(node.text);

    const el = isScript(node) ? inertScript(node.namespace) : node.namespace ? doc.createElementNS(node.namespace, node.tag) : doc.createElement(node.tag);
    const attrs = node.attrs ?? NONE;
    for (const name in attrs) if (Object.hasOwn(attrs, name) && !runsScript(name)) el.setAttribute(name, safeAttribute(name, attrs[name]));
    // Children before live state and properties, so a <select> has its
    // options by the time its value is set.
    if (typeof node.html === "string") {
      rawHtml.add(el);
      el.innerHTML = node.html;
    } else {
      for (const child of node.children ?? []) el.appendChild(create(child));
    }
    for (const name in LIVE) if (Object.hasOwn(attrs, name)) syncLive(el, name);
    if (node.props) for (const [name, value] of Object.entries(node.props)) setProperty(el, name, value);
    if (node.events) for (const [name, options] of Object.entries(node.events)) setEvent(el, name, options);
    return el;
  }

  // A script the page makes from a view never runs, wherever its view came
  // from. One made by parsing HTML into an element outside the document is
  // marked as already started, so adding it to the page, giving it a `src`
  // or changing its text doesn't run it either.
  function inertScript(namespace: string | undefined) {
    const holder = doc.createElement("div");
    holder.innerHTML = namespace === SVG ? "<svg><script></script></svg>" : "<script></script>";
    const script = holder.getElementsByTagName("script")[0];
    script.remove();
    return script;
  }

  // `value`, `checked` and `selected` are sent as attributes so they show up
  // in server-rendered HTML. Once a user has typed or clicked, the attribute
  // no longer drives what's on screen, so mirror it onto the live property.
  function syncLive(el: Element, name: string) {
    if (!isLive(el, name)) return;
    writeLive(el, name, name === "value" ? (el.getAttribute("value") ?? "") : el.hasAttribute(name));
  }

  function isLive(el: Element, name: string) {
    return Object.hasOwn(LIVE, name) && el.namespaceURI === XHTML && LIVE[name].has(el.localName);
  }

  // Updates lag behind the user: by the time the update for "Ba" arrives
  // they may have typed "Baz". So remember what each element reported, and
  // treat an update matching one of those as an echo of the past rather than
  // an instruction. Anything else, like clearing a field, is applied.
  function writeLive(el: Element, name: string, want: unknown) {
    // One change can arrive as two patches (an attribute and a property), so
    // an echo stays an echo for the rest of its batch.
    if (echoed.get(el)?.[name] === want) return;
    const pending = reported.get(el)?.[name as keyof Reported];
    if (pending && pending.length) {
      const echo = pending.indexOf(want);
      if (echo !== -1) {
        pending.splice(0, echo + 1);
        echoed.set(el, { ...echoed.get(el), [name]: want });
        return;
      }
      pending.length = 0;
    }
    if (properties(el)[name] !== want) assign(el, name, want); // Leaves the caret alone when unchanged.
  }

  function remember(el: Element) {
    for (const name of ["value", "checked"] as const) {
      if (!isLive(el, name)) continue;
      let byName = reported.get(el);
      if (!byName) reported.set(el, (byName = { value: [], checked: [] }));
      const pending = byName[name];
      const now = properties(el)[name];
      if (pending[pending.length - 1] !== now) pending.push(now);
      if (pending.length > 64) pending.shift();
    }
  }

  function setProperty(el: Element, name: string, value: unknown) {
    if (isPrototypeKey(name) || setsHtml(name)) return;
    value = safeProperty(name, value);
    let names = assigned.get(el);
    if (!names) assigned.set(el, (names = new Set()));
    names.add(name);
    if (isLive(el, name)) {
      let live = wanted.get(el);
      if (!live) wanted.set(el, (live = {}));
      live[name] = value;
      writeLive(el, name, value);
    } else assign(el, name, value);
  }

  // A property the element won't take, like a read-only one, a file input's
  // value, or one whose setter throws, stays as it was, and the rest of the
  // view still goes on the page.
  function assign(el: Element, name: string, value: unknown) {
    try {
      properties(el)[name] = value;
    } catch (error) {
      console.warn(`Jorn: a ${el.localName} element wouldn't take ${JSON.stringify(name)}: ${messageOf(error)}`);
    }
  }

  // A removed property goes back to what a fresh element would have, unless
  // an attribute of the same name now says otherwise.
  function resetProperty(el: Element, name: string) {
    if (isPrototypeKey(name) || setsHtml(name)) return;
    assigned.get(el)?.delete(name);
    const fresh = el.localName.includes("-") ? null : defaultsFor(el);
    if (fresh && name in fresh) {
      const value = el.hasAttribute(name)
        ? typeof properties(fresh)[name] === "boolean"
          ? true
          : el.getAttribute(name)
        : properties(fresh)[name];
      setProperty(el, name, value);
      assigned.get(el)?.delete(name);
      if (wanted.has(el)) delete wanted.get(el)![name];
    } else {
      try {
        delete properties(el)[name];
      } catch {
        // One the element defines itself, which it keeps.
      }
      if (name in el) assign(el, name, undefined); // A setter on a custom element's prototype.
    }
  }

  function defaultsFor(el: Element) {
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
  function adoptChildren(parent: Element | ShadowRoot, children: Node[]) {
    let at = parent.firstChild;
    for (let i = 0; i < children.length; i++) {
      const node = children[i];
      const isText = "text" in node;
      // Comments aren't Jorn's, and whitespace between elements is only
      // formatting, unless text belongs here.
      // Nor is anything something else put among Jorn's nodes.
      while (at && (foreign.has(at) || !isTextOrElement(at) || (!isText && isBlank(at)))) at = drop(at);
      if (!at) {
        parent.appendChild(place(create(node)));
        continue;
      }
      if ("text" in node) {
        // The HTML parser joins adjacent text into one node, and makes no
        // node for empty text, so put them back.
        if (!isTextNode(at) || node.text === "") {
          parent.insertBefore(place(create(node)), at);
          continue;
        }
        const next = children[i + 1];
        if (next && "text" in next && at.data.length > node.text.length && at.data.startsWith(node.text)) {
          place(at.splitText(node.text.length));
        }
      }
      at = adopt(at, node).nextSibling;
    }
    while (at) at = drop(at);
    mixed.delete(parent);
  }

  // Make `dom` into `node`, and return what's in its place now: `dom`, or a
  // new node if `dom` couldn't be kept.
  function adopt(dom: ChildNode, node: Node): ChildNode {
    if ("text" in node) {
      if (!isTextNode(dom)) return replace(dom, node);
      if (dom.data !== node.text) dom.data = node.text;
      return dom;
    }
    const namespace = node.namespace || XHTML;
    const tag = namespace === XHTML ? node.tag.toLowerCase() : node.tag;
    if (!isElement(dom) || dom.namespaceURI !== namespace || dom.localName !== tag) return replace(dom, node);

    // Attributes. HTML elements' attribute names are case-insensitive.
    const html = namespace === XHTML;
    const attrs = Object.entries(node.attrs ?? NONE).filter(([name]) => !runsScript(name));
    const wanted = new Set(attrs.map(([name]) => (html ? name.toLowerCase() : name)));
    const live = new Set<string>();
    for (const { name } of [...dom.attributes]) {
      if (wanted.has(html ? name.toLowerCase() : name)) continue;
      dom.removeAttribute(name);
      live.add(name);
    }
    for (const [name, given] of attrs) {
      const value = safeAttribute(name, given);
      if (attributeIs(dom, name, value)) {
        // Server-rendered HTML holds a textarea's value as its content. It
        // goes on as the attribute too, as on a textarea the page makes, so
        // it can put back a change, and what the user typed stays.
        if (!dom.hasAttribute(name)) dom.setAttribute(name, value);
        continue;
      }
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
      const children = node.children ?? [];
      if (!(html && tag === "textarea" && children.length === 0)) adoptChildren(dom, children);
    }

    // Live state only where the attribute changed, so what the user typed or
    // clicked before the app started stays. Then properties and handlers,
    // which HTML can't carry.
    for (const name of live) syncLive(dom, name);
    const props = node.props ?? NONE;
    const events = node.events ?? NONE;
    for (const name of [...(assigned.get(dom) ?? [])]) if (!Object.hasOwn(props, name)) resetProperty(dom, name);
    for (const [name, value] of Object.entries(props)) setProperty(dom, name, value);
    for (const name of [...(handlers.get(dom)?.keys() ?? [])]) if (!Object.hasOwn(events, name)) removeEvent(dom, name);
    for (const [name, options] of Object.entries(events)) setEvent(dom, name, options);
    return dom;
  }

  function replace(dom: ChildNode, node: Node) {
    const fresh = place(create(node));
    dom.replaceWith(fresh);
    return fresh;
  }

  function drop(dom: ChildNode) {
    const next = dom.nextSibling;
    dom.remove();
    return next;
  }

  // A textarea's `value` attribute is its content in server-rendered HTML.
  function attributeIs(el: Element, name: string, value: string) {
    if (el.getAttribute(name) === value) return true;
    return (
      name === "value" &&
      el.namespaceURI === XHTML &&
      el.localName === "textarea" &&
      !el.hasAttribute(name) &&
      (el as HTMLTextAreaElement).defaultValue === value
    );
  }

  // Raw HTML as the browser would serialize it in this element, to compare
  // with what's there without rewriting content that's the same.
  function reparsed(el: Element, html: string) {
    const scratch = doc.createElementNS(el.namespaceURI, el.localName);
    scratch.innerHTML = html;
    return scratch.innerHTML;
  }

  // ---- Events --------------------------------------------------------------

  function setEvent(el: Element, name: string, options: EventOptions) {
    let byName = handlers.get(el);
    if (!byName) handlers.set(el, (byName = new Map()));
    if (!byName.has(name)) el.addEventListener(name, listen);
    byName.set(name, options);
  }

  function removeEvent(el: Element, name: string) {
    const byName = handlers.get(el);
    if (byName && byName.delete(name)) el.removeEventListener(name, listen);
    held.get(el)?.get(name)?.cancel();
    held.get(el)?.delete(name);
  }

  function listen(event: Event) {
    const el = event.currentTarget as Element;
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
    const fields = fieldsOf(el, event.target);
    const field = fields.length > 0 ? ++fieldEvents : undefined;
    for (const each of fields) {
      remember(each);
      unsettled.set(each, field!);
    }
    const include = options.include ?? NO_FIELDS;
    const payload: Record<string, unknown> = raw ? (event as unknown as Record<string, unknown>) : pick(event, include);
    if (include.includes("formFields")) payload.formFields = formFields(event);
    // An advanced handler decides for itself, on top of its options. Its
    // program is in this page, so it can answer before we return.
    if (options.advanced && decide) {
      const answer = decide({ path, name: event.type, event: payload });
      if (answer?.preventDefault === true) event.preventDefault();
      if (answer?.stopPropagation === true) event.stopPropagation();
    }
    if ((options.debounce ?? 0) > 0 || (options.throttle ?? 0) > 0) {
      limited(el, event.type, options, payload, field);
    } else {
      flushHeld();
      send({ path, name: event.type, event: payload }, field);
    }
  }

  // The fields whose value or checked state an event may have changed: its
  // element's, and its target's, for a handler on a form or another
  // ancestor. Only Jorn's own.
  function fieldsOf(el: Element, target: EventTarget | null) {
    const fields: Element[] = [];
    if (isField(el)) fields.push(el);
    const other = target as Element | null;
    if (other && other !== el && other.nodeType === 1 && isField(other) && pathOf(other)) fields.push(other);
    return fields;
  }

  function isField(el: Element) {
    return isLive(el, "value") || isLive(el, "checked");
  }

  // The program has handled every field event up to `field`, and its view
  // since is on the page. A field the user changed, with no events of its
  // own still on their way, shows what the view says, which is what the
  // user's change became, or what it was before if the program turned it
  // down. Choosing a radio button unchecks another, so its group is put back
  // too.
  function handled(field: number) {
    for (const [el, last] of unsettled) {
      if (last > field) continue;
      unsettled.delete(el);
      reported.delete(el);
      for (const each of radioGroup(el)) putBack(each);
    }
  }

  function putBack(el: Element) {
    if (unsettled.has(el) || !el.isConnected) return;
    // A file input's value can only be cleared, which would lose the file.
    if (el.localName === "input" && (el as HTMLInputElement).type === "file") return;
    putBackLive(el, "value");
    putBackLive(el, "checked");
    if (el.localName === "select") for (const option of (el as HTMLSelectElement).options) putBackLive(option, "selected");
  }

  function putBackLive(el: Element, name: string) {
    if (!isLive(el, name)) return;
    const live = wanted.get(el);
    // What a property sets wins over the attribute, as when the field was made.
    const want = live && Object.hasOwn(live, name) ? live[name] : name === "value" ? el.getAttribute(name) : el.hasAttribute(name) ? true : undefined;
    // A field the view doesn't set is the user's.
    if (want === undefined || want === null) return;
    if (properties(el)[name] !== want) assign(el, name, want);
  }

  function radioGroup(el: Element): Element[] {
    const input = el as HTMLInputElement;
    if (el.localName !== "input" || input.type !== "radio" || !input.name) return [el];
    return [...container.querySelectorAll("input")].filter(
      (other) => other === el || (other.type === "radio" && other.name === input.name && other.form === input.form),
    );
  }

  // Debounce and throttle hold events back here, so dropped ones never leave
  // the page. What's held is the latest event's payload, picked when it
  // fired. Its path is worked out when it's sent, so it fits the tree on
  // screen by then, and an element that's gone by then sends nothing.
  function limited(el: Element, name: string, { debounce = 0, throttle = 0 }: EventOptions, payload: Record<string, unknown>, field: number | undefined) {
    let byName = held.get(el);
    if (!byName) held.set(el, (byName = new Map()));
    let limit = byName.get(name);
    if (!limit) byName.set(name, (limit = new Limit(el, name)));
    const current = limit;

    if (debounce > 0) {
      // Send the last one once they stop. With throttle too, don't hold
      // them back longer than that.
      current.hold(payload, field);
      clearTimeout(current.debounce);
      current.debounce = setTimeout(() => current.flush(), debounce);
      if (throttle > 0 && !current.throttle) current.throttle = setTimeout(() => current.flush(), throttle);
    } else if (current.throttle) {
      // Throttle on its own, mid-interval: keep the latest.
      current.hold(payload, field);
    } else {
      // The first goes now. The latest one held during the interval goes
      // when it ends, and starts the next one.
      flushHeld();
      report(el, name, payload, field);
      const interval = () => {
        current.throttle = setTimeout(() => {
          current.throttle = undefined;
          if (!current.waiting) return;
          current.flush();
          interval();
        }, throttle);
      };
      interval();
    }
  }

  // Held events, in the order they last fired. They go before any event
  // that fires after them, so a submit never overtakes the debounced typing
  // that came before it.
  const holding = new Set<Limit>();

  class Limit {
    el: Element;
    name: string;
    pending: Record<string, unknown> | undefined = undefined;
    field: number | undefined = undefined;
    waiting = false;
    debounce: ReturnType<typeof setTimeout> | undefined = undefined;
    throttle: ReturnType<typeof setTimeout> | undefined = undefined;

    constructor(el: Element, name: string) {
      this.el = el;
      this.name = name;
    }

    hold(payload: Record<string, unknown>, field: number | undefined) {
      this.pending = payload;
      this.field = field;
      this.waiting = true;
      holding.delete(this);
      holding.add(this);
    }

    flush() {
      const { waiting, pending, field } = this;
      this.cancel();
      if (waiting && pending) report(this.el, this.name, pending, field);
    }

    cancel() {
      clearTimeout(this.debounce);
      clearTimeout(this.throttle);
      this.debounce = this.throttle = undefined;
      this.waiting = false;
      this.pending = undefined;
      this.field = undefined;
      holding.delete(this);
    }
  }

  function flushHeld() {
    for (const limit of [...holding]) limit.flush();
  }

  function report(el: Element, name: string, payload: Record<string, unknown>, field: number | undefined) {
    const path = pathOf(el);
    if (path) send({ path, name, event: payload }, field);
  }

  // Paths are computed when the event fires, so they're always correct for
  // the tree on screen, whatever patches have moved things around.
  function pathOf(node: ChildNode | ParentNode): Path | null {
    catchUp();
    const root = childOf(container, 0);
    const path: Path = [];
    while (node !== root) {
      const parent = node.parentNode;
      if (!parent || parent === container || foreign.has(node)) return null;
      path.push(positionOf(parent, node as ChildNode));
      node = parent;
    }
    return path.reverse();
  }

  // ---- Other nodes among Jorn's -------------------------------------------

  // Watch the container for nodes something else adds, from the first
  // mount on: until then, whatever it holds is there to be adopted. A
  // mutation observer hears about Jorn's own changes too, so each one starts
  // by taking note of what came before it, and ends by setting aside what it
  // placed itself.
  function watch() {
    if (!observer || observing) return;
    observer.observe(container, { childList: true, subtree: true });
    observing = true;
  }

  function notice(records: MutationRecord[]) {
    for (const record of records) {
      if (!managed(record.target)) continue;
      for (const added of record.addedNodes) {
        if (placed.has(added)) continue;
        foreign.add(added);
        mixed.add(record.target);
      }
    }
  }

  // Take note of what changed since Jorn last changed anything.
  function catchUp() {
    if (observer && !changing) notice(observer.takeRecords());
  }

  // At the end of a change: whatever Jorn didn't place is someone else's,
  // like what a custom element adds to itself as it's connected.
  function settle() {
    if (observer) notice(observer.takeRecords());
    placed.clear();
  }

  function place<T extends ChildNode>(node: T): T {
    if (observer) placed.add(node);
    return node;
  }

  // Whether Jorn decides what's in `target`: the container, or an element of
  // the view that isn't raw HTML or inside something else's node.
  function managed(target: { parentNode: ParentNode | null }): boolean {
    let at: { parentNode: ParentNode | null } | null = target;
    while (at && at !== container) {
      if (foreign.has(at) || rawHtml.has(at as Element)) return false;
      at = at.parentNode;
    }
    return at === container;
  }

  // A child of `parent`, counting only Jorn's nodes.
  function childOf(parent: ParentNode, index: number): ChildNode | null {
    if (!mixed.has(parent)) return parent.childNodes.item(index);
    let at = parent.firstChild;
    for (let i = 0; at; at = at.nextSibling) {
      if (foreign.has(at)) continue;
      if (i++ === index) return at;
    }
    return null;
  }

  // How many of `parent`'s children are Jorn's.
  function countOf(parent: ParentNode): number {
    if (!mixed.has(parent)) return parent.childNodes.length;
    let count = 0;
    for (let at = parent.firstChild; at; at = at.nextSibling) if (!foreign.has(at)) count++;
    return count;
  }

  // Where `node` is among `parent`'s children, counting only Jorn's.
  function positionOf(parent: ParentNode, node: ChildNode): number {
    if (!mixed.has(parent)) return Array.prototype.indexOf.call(parent.childNodes, node);
    let index = 0;
    for (let at = parent.firstChild; at && at !== node; at = at.nextSibling) if (!foreign.has(at)) index++;
    return index;
  }

  // ---- Patches -------------------------------------------------------------

  function resolve(path: Path): ChildNode {
    let node: ChildNode | null | undefined = childOf(container, 0);
    // `item` rather than indexing, so a step can only ever reach a child. Raw
    // HTML is opaque: no path leads inside it.
    for (const index of path) {
      node = node && isElement(node) && !rawHtml.has(node) && Number.isInteger(index) ? childOf(node, index) : undefined;
    }
    if (!node) throw new Error(`Jorn: no node at path [${path}]`);
    return node;
  }

  function elementAt(path: Path): Element {
    const node = resolve(path);
    if (!isElement(node)) throw new Error(`Jorn: expected an element at path [${path}]`);
    return node;
  }

  // An element whose children Jorn manages, as opposed to raw HTML.
  function parentAt(path: Path): Element {
    const el = elementAt(path);
    if (rawHtml.has(el)) throw new Error(`Jorn: the element at path [${path}] holds raw HTML`);
    return el;
  }

  function childAt(el: Element, index: number, path: Path): ChildNode {
    const child = Number.isInteger(index) ? childOf(el, index) : null;
    if (!child) throw new Error(`Jorn: no child ${index} at path [${path}]`);
    return child;
  }

  function applyPatch(patch: Patch) {
    switch (patch.op) {
      case "replace": {
        resolve(patch.path).replaceWith(place(create(patch.node)));
        break;
      }
      case "set-text": {
        const node = resolve(patch.path);
        if (!isTextNode(node)) throw new Error(`Jorn: expected text at path [${patch.path}]`);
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
        if (runsScript(patch.name)) break;
        el.setAttribute(patch.name, safeAttribute(patch.name, patch.value));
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
        for (const node of patch.nodes) fragment.appendChild(place(create(node)));
        el.appendChild(fragment);
        break;
      }
      case "truncate": {
        const el = parentAt(patch.path);
        if (mixed.has(el)) {
          let kept = 0;
          for (let at = el.firstChild; at; ) {
            const next: ChildNode | null = at.nextSibling;
            if (!foreign.has(at) && kept++ >= patch.length) at.remove();
            at = next;
          }
        } else {
          while (el.childNodes.length > patch.length) el.lastChild?.remove();
        }
        break;
      }
      case "insert": {
        const el = parentAt(patch.path);
        if (patch.index < 0 || patch.index > countOf(el)) throw new Error(`Jorn: no index ${patch.index} at path [${patch.path}]`);
        el.insertBefore(place(create(patch.node)), childOf(el, patch.index));
        break;
      }
      case "move": {
        const el = parentAt(patch.path) as Element & { moveBefore?: (node: ChildNode, before: ChildNode | null) => void };
        const child = place(childAt(el, patch.from, patch.path));
        // `to` counts siblings with the child already taken out.
        if (patch.to < 0 || patch.to >= countOf(el)) throw new Error(`Jorn: no index ${patch.to} at path [${patch.path}]`);
        const before = childOf(el, patch.to < patch.from ? patch.to : patch.to + 1);
        // moveBefore keeps focus, selection and running animations where
        // insertBefore would reset them. Older browsers fall back.
        if (typeof el.moveBefore === "function") el.moveBefore(child, before);
        else el.insertBefore(child, before);
        break;
      }
      case "remove": {
        const el = parentAt(patch.path);
        childAt(el, patch.index, patch.path).remove();
        break;
      }
      default:
        throw new Error(`Jorn: unknown patch op ${JSON.stringify((patch as { op: unknown }).op)}`);
    }
  }

  // ---- Instructions --------------------------------------------------------

  function byId(id: string): HTMLElement | null {
    const root = container.getRootNode() as Document | ShadowRoot | Element;
    const found = "getElementById" in root ? root.getElementById(id) : doc.getElementById(id);
    if (!found) console.warn(`Jorn: no element with id ${JSON.stringify(id)}`);
    return found;
  }

  function runInstruction(instruction: Instruction) {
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
        const CustomEventOf = doc.defaultView?.CustomEvent ?? CustomEvent;
        host.dispatchEvent(new CustomEventOf(instruction.name, { detail: instruction.detail, bubbles: true, composed: true }));
        break;
      }
      case "client": {
        const effect = Object.hasOwn(effects, instruction.name) ? effects[instruction.name] : undefined;
        if (typeof effect !== "function") {
          console.warn(`Jorn: no client effect called ${JSON.stringify(instruction.name)}`);
          break;
        }
        try {
          effect(instruction.payload, { container: host });
        } catch (error) {
          reportError(doc, error);
        }
        break;
      }
      case "call": {
        // It runs now, right after the patches, and its answer goes back
        // once it's ready, never before `run` returns. It goes as JSON, so a
        // program on a server gets the same.
        const { id, name, payload } = instruction;
        const effect = Object.hasOwn(effects, name) ? effects[name] : undefined;
        if (typeof effect === "function") {
          new Promise((resolve) => resolve(effect(payload, { container: host }))).then(
            (value) => answer(returned(id, name, value)),
            (error) => answer({ call: id, error: messageOf(error) }),
          );
        } else {
          queueMicrotask(() => answer({ call: id, missing: true }));
        }
        break;
      }
      case "provide":
        provide(instruction.key, instruction.value);
        break;
      case "subscribe":
        request(instruction.key);
        break;
      case "unsubscribe":
        forget(instruction.key);
        break;
      case "form-value":
        if (forms) withInternals("a form value", (given) => given.setFormValue(instruction.value));
        break;
      case "state":
        withInternals("a state", (given) => {
          if (instruction.on) given.states.add(instruction.name);
          else given.states.delete(instruction.name);
        });
        break;
      default:
        console.warn(`Jorn: no effect called ${JSON.stringify((instruction as { effect: unknown }).effect)}`);
    }
  }

  // Form values and states belong to a component's element. A
  // `<jorn-server-component>` has states, and no part in forms.
  function withInternals(what: string, use: (given: ElementInternals) => void) {
    if (!internals) {
      console.warn(`Jorn: only a component's element can have ${what}`);
      return;
    }
    try {
      use(internals);
    } catch (error) {
      console.warn(`Jorn: couldn't set ${what}: ${messageOf(error)}`);
    }
  }

  // ---- Contexts ------------------------------------------------------------
  //
  // The context protocol: an element that wants a value dispatches a
  // `context-request` event, which bubbles up through shadow roots and slots
  // until something that provides its key answers by calling its callback.
  // A request that subscribes is called again every time the value changes,
  // until it calls the function it was given to unsubscribe.
  //
  // Elements start in any order, so a provider can come after the request.
  // A provider announces each key it starts providing with a
  // `context-provider` event, and a request nobody answered asks again then.

  type Callback = (value: unknown, unsubscribe?: () => void) => void;
  type Request = Event & { context?: unknown; contextTarget?: Element; callback?: Callback; subscribe?: boolean };

  const provided = new Map<string, { value: unknown; subscribers: Map<Callback, () => void> }>();
  // What the program subscribes to, and how to let go of the provider that
  // answered, if one has. Only answers to the latest request for a key count.
  const subscribed = new Map<string, (() => void) | null>();
  const asking = new Map<string, Event>();
  const unanswered = new Set<string>();
  // Where the program listens for providers that come late: the document
  // the host was in when it asked, which changes when it's adopted.
  let listening: Document | null = null;

  container.addEventListener("context-request", (event) => {
    const { context: key, callback, subscribe } = event as Request;
    if (typeof key !== "string" || typeof callback !== "function") return;
    // The app's own requests are for whoever is above it.
    if (event.composedPath()[0] === host) return;
    const given = provided.get(key);
    if (!given) return;
    event.stopImmediatePropagation();
    if (subscribe) {
      const unsubscribe = () => {
        given.subscribers.delete(callback);
      };
      given.subscribers.set(callback, unsubscribe);
      callback(given.value, unsubscribe);
    } else {
      callback(given.value);
    }
  });

  function provide(key: string, value: unknown) {
    const given = provided.get(key);
    if (!given) {
      provided.set(key, { value, subscribers: new Map() });
      const EventOf = doc.defaultView?.Event ?? Event;
      host.dispatchEvent(Object.assign(new EventOf("context-provider", { bubbles: true, composed: true }), { context: key, contextTarget: host }));
      return;
    }
    given.value = value;
    for (const [callback, unsubscribe] of [...given.subscribers]) {
      try {
        callback(value, unsubscribe);
      } catch (error) {
        reportError(doc, error);
      }
    }
  }

  // Ask whoever is above for the value of `key`, and keep listening.
  function request(key: string) {
    letGo(subscribed.get(key));
    subscribed.set(key, null);
    const EventOf = doc.defaultView?.Event ?? Event;
    const event: Request = new EventOf("context-request", { bubbles: true, composed: true });
    const callback: Callback = (value, unsubscribe) => {
      const current = subscribed.get(key);
      // Stopped listening, or asked again since.
      if (current === undefined || event !== asking.get(key)) {
        letGo(unsubscribe);
        return;
      }
      answered(key);
      if (current && unsubscribe !== current) letGo(current);
      subscribed.set(key, unsubscribe ?? null);
      context({ context: { key, value: value === undefined ? null : value } });
    };
    asking.set(key, event);
    unanswered.add(key);
    Object.assign(event, { context: key, contextTarget: host, callback, subscribe: true });
    host.dispatchEvent(event);
    if (unanswered.has(key) && !listening) {
      listening = host.ownerDocument;
      listening.addEventListener("context-provider", providerCame);
    }
  }

  function providerCame(event: Event) {
    const key = (event as Request).context;
    if (typeof key === "string" && unanswered.has(key) && event.composedPath()[0] !== host) request(key);
  }

  function answered(key: string) {
    unanswered.delete(key);
    if (!unanswered.size) {
      listening?.removeEventListener("context-provider", providerCame);
      listening = null;
    }
  }

  // Unsubscribe from a provider, which may be anyone's code.
  function letGo(unsubscribe: (() => void) | null | undefined) {
    try {
      unsubscribe?.();
    } catch (error) {
      reportError(doc, error);
    }
  }

  function forget(key: string) {
    letGo(subscribed.get(key));
    subscribed.delete(key);
    asking.delete(key);
    answered(key);
  }

  return {
    /**
     * Render a whole tree. The nodes the container already holds are kept
     * where they fit, so server-rendered HTML, or an earlier mount, comes to
     * life without being rebuilt, and the rest is replaced.
     */
    mount(node) {
      watch();
      catchUp();
      changing = true;
      try {
        adoptChildren(container, [node]);
      } finally {
        changing = false;
        settle();
      }
    },

    /** Apply a list of patches, strictly in order. */
    patch(patches) {
      catchUp();
      echoed = new Map();
      changing = true;
      try {
        for (const patch of patches) applyPatch(patch);
      } finally {
        changing = false;
        echoed = new Map();
        settle();
      }
    },

    /** Run patcher instructions from Jorn.Effect, in order, after patching. */
    run(instructions) {
      for (const instruction of instructions) {
        try {
          runInstruction(instruction);
        } catch (error) {
          reportError(doc, error);
        }
      }
    },

    /**
     * Provide and subscribe to exactly these contexts, as a whole view says:
     * stop providing and subscribing to the rest.
     */
    contexts({ provide: values, subscribe: keys }) {
      for (const key of [...provided.keys()]) if (!Object.hasOwn(values, key)) provided.delete(key);
      for (const [key, value] of Object.entries(values)) provide(key, value);
      const wanted = new Set(keys);
      for (const key of [...subscribed.keys()]) if (!wanted.has(key)) forget(key);
      for (const key of wanted) if (!subscribed.has(key)) request(key);
    },

    /**
     * The host was added to the page, maybe somewhere else, or taken out.
     * Subscriptions ask again from where it is, or let go of their providers
     * until it's back.
     */
    connected(yes) {
      for (const [key, unsubscribe] of [...subscribed]) {
        letGo(unsubscribe);
        subscribed.set(key, null);
        asking.delete(key);
        answered(key);
        if (yes) request(key);
      }
    },

    /**
     * The program has handled the field events numbered up to `field`, and
     * its view since is on the page. See `connect`.
     */
    handled(field) {
      if (Number.isInteger(field)) handled(field);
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
        observer?.takeRecords();
        observer?.disconnect();
        observing = false;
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
 *     effects: { copy: (text) => ... },        // for Effect.client and Effect.call
 *   });
 *   app.ports.notify.send("Saved");            // the program's own ports
 *   app.shutdown();                            // stop and empty the container
 *
 * The program has to declare ports called `toJorn` and `fromJorn`. If yours
 * are named differently, pass `ports: { toJorn: "...", fromJorn: "..." }`.
 * Any other ports it declares are the page's, in `ports`, as they would be
 * from `Elm.Main.init`.
 *
 * Handlers get the whole event object, so a decoder can read any field. On a
 * server they get only the fields their `Event.include` names, as JSON. Pass
 * `strict: true` to give them only those here too, for an app that also runs
 * on a server: a decoder that reads a field it doesn't include then fails in
 * the page, where you're working, and not later on the server.
 */
export function start(
  program: Program,
  container: Element,
  options: { flags?: unknown; effects?: Record<string, ClientEffect>; ports?: { toJorn?: string; fromJorn?: string }; strict?: boolean } = {},
): { ports: Ports; shutdown: () => void } {
  const { ports, shutdown } = launch(program, container, options);
  return { ports, shutdown };
}

type PortNames = { toJorn?: string; fromJorn?: string };

// What `start` does, in a container element or in a component's shadow root,
// giving back what a component's element needs too: a way to tell the
// program what happens to it, and the patcher. `early` is what a component's
// element reported before its program started, which its first view shows.
function launch(
  program: Program,
  container: Element | ShadowRoot,
  {
    flags,
    effects = {},
    ports = {},
    strict = false,
  }: { flags?: unknown; effects?: Record<string, ClientEffect>; ports?: PortNames; strict?: boolean },
  internals?: ElementInternals,
  early: ToProgram[] = [],
): { ports: Ports; shutdown: () => void; tell: (message: ToProgram) => void; jorn: Patcher } {
  const { toJorn = "toJorn", fromJorn = "fromJorn" } = ports;
  const doc = (isShadowRoot(container) ? container.host : container).ownerDocument;
  const view = doc.defaultView;
  installSetters(view);

  // The program draws its views itself, with elm/virtual-dom, starting from
  // what the container holds: HTML from `jorn build` or a server is taken
  // over where it fits the first view, and so is anything typed into it
  // before the program started.
  const root = rootOf(container, doc);
  const typed = typedInto(root);
  const app = program.init({
    node: root,
    flags: [{ direct: true, strict, url: view?.location.href, early } satisfies Details, flags ?? null],
  });
  restoreTyped(typed);
  const out = app.ports?.[toJorn];
  const into = app.ports?.[fromJorn];
  if (!out?.subscribe || !into?.send) {
    throw new TypeError(`Jorn: start needs a program with ports called ${toJorn} and ${fromJorn}`);
  }
  const tell = (message: ToProgram) => into.send(message);
  // What the page tells the program while it applies a message from it. An
  // exception from the program's update mustn't get back into Elm's
  // scheduler from there, where it would stop every program compiled into
  // the same file, so it's reported on its own.
  const tellSafely = (message: ToProgram) => {
    try {
      tell(message);
    } catch (error) {
      reportError(doc, error);
    }
  };

  // The patcher runs instructions and keeps contexts. The program's own
  // handlers take the events, so this one never gets any.
  const jorn = connect(container, {
    send: () => {},
    raw: !strict,
    effects,
    answer: (answer) => running && tell(answer),
    context: (value) => running && tell(value),
    internals,
  });
  const routes = router(container, (message) => running && tellSafely(message));
  // elm/virtual-dom draws in the next animation frame after the program's
  // update. A callback asked for after that runs after the drawing, in the
  // same frame, so instructions find the elements the view just made.
  const afterDrawing =
    typeof view?.requestAnimationFrame === "function"
      ? (callback: () => void) => view.requestAnimationFrame(callback)
      : (callback: () => void) => setTimeout(callback, 0);
  let running = true;

  function receive(message: FromProgram) {
    if (!running) return;
    if ("mount" in message) {
      jorn.contexts(message.contexts ?? { provide: {}, subscribe: [] });
      routes.follow(message.routing === true);
    }
    if ("title" in message && typeof message.title === "string") routes.title(message.title);
    if ("patches" in message || "mount" in message) {
      const instructions = "patches" in message ? (message.instructions ?? []) : [];
      const painted = message.painted === true;
      // Form values, states and contexts don't touch the view, so they
      // happen now, with the update. The rest wait for the drawing.
      const now = instructions.filter((instruction) => UNDRAWN.has(instruction.effect));
      const later = instructions.filter((instruction) => !UNDRAWN.has(instruction.effect));
      if (now.length > 0) jorn.run(now);
      if (later.length > 0 || painted) {
        afterDrawing(() => {
          if (!running) return;
          jorn.run(later);
          if (painted) tellSafely({ painted: true });
        });
      }
    }
    if ("navigate" in message) routes.navigate(message.navigate);
    // Messages that arrive before the frame are handled together, and
    // elm/virtual-dom draws once, in the frame after.
    if ("frame" in message) queueMicrotask(() => running && tellSafely({ frame: true }));
    if ("error" in message && message.error) console.warn(`Jorn: ${message.error}`);
  }
  out.subscribe(receive);

  // Something else changed the nodes the program drew, like a browser
  // extension, so elm/virtual-dom's next patch doesn't fit and throws, from
  // its animation frame. The program draws its whole view again.
  // Once a second at most: a whole view that can't be drawn would fail the
  // same way again.
  let redrawing = false;
  let redrawn = -Infinity;
  function recover(event: ErrorEvent) {
    const name = (event.error as { name?: unknown } | null)?.name;
    if (!running || redrawing || (name !== "TypeError" && name !== "NotFoundError" && name !== "HierarchyRequestError")) return;
    if (Date.now() - redrawn < 1000) return;
    redrawn = Date.now();
    redrawing = true;
    queueMicrotask(() => {
      redrawing = false;
      if (!running) return;
      console.warn("Jorn: the page's view didn't fit what the program drew last. Drawing it all again.");
      tellSafely({ redraw: true });
    });
  }
  view?.addEventListener("error", recover);

  return {
    /**
     * The program's other ports, by name: `send` into the ones it subscribes
     * to, and `subscribe` to the ones it sends on. Elm leaves out ports the
     * program never uses.
     */
    ports: otherPorts(app.ports ?? {}, toJorn, fromJorn),

    /** Stop the program and empty the container. Its ports go quiet. */
    shutdown() {
      if (!running) return;
      running = false;
      routes.follow(false);
      out.unsubscribe(receive);
      view?.removeEventListener("error", recover);
      jorn.connected(false);
      tell({ shutdown: true });
      jorn.unmount();
    },

    tell: (message) => running && tell(message),
    jorn,
  };
}

/**
 * Show a Jorn program that runs on a server in `container`, in server mode:
 * the program runs in `server/jorn.ts`, and this page applies its patches and
 * sends back events.
 *
 *   import { stream } from "./jorn.js";
 *
 *   const app = stream(document.getElementById("app"), "/app", {
 *     flags,                                   // sent to the server, untrusted there
 *     effects: { copy: (text) => ... },        // for Effect.client and Effect.call
 *   });
 *   app.close();                               // disconnect and empty the container
 *
 * A relative `url` is resolved against the page's address. `csrfToken` goes
 * to the server with `flags`, for its `authorize` check. `flags` can be a
 * function, called each time the page connects, so a fresh session after a
 * reconnect starts from what's current. The page's own address goes to the
 * server too, for apps with URL routing.
 *
 * `transport` is how the page reaches the server. `websocket`, the default,
 * makes `http` and `https` addresses `ws` and `wss`. Where a host or proxy
 * doesn't allow websockets, `sse` brings the server's messages down an event
 * stream and sends the page's in POSTs, and `polling` asks for news in
 * requests the server holds until there is some, which works wherever HTTP
 * does.
 *
 * If the connection drops, the page reconnects, backing off up to five
 * seconds between tries, and picks up its session where it left off.
 * `heartbeat` is how often, in milliseconds, it checks that the server is
 * still there. The container's `data-jorn-connection` attribute says how
 * it's going: `connecting`, `open`, `reconnecting` or `closed`.
 */
export function stream(
  container: Element,
  url: string | URL,
  options: StreamOptions = {},
): { close: () => void } {
  const { close } = streaming(container, url, options, {});
  return { close };
}

/** What `stream` is given. See `stream`. */
export type StreamOptions = {
  flags?: unknown;
  csrfToken?: string;
  effects?: Record<string, ClientEffect>;
  heartbeat?: number;
  transport?: Transport;
};

/** How a page reaches its server component. See `stream`. */
export type Transport = "websocket" | "sse" | "polling";
const TRANSPORTS: readonly string[] = ["websocket", "sse", "polling"] satisfies Transport[];

// What a `<jorn-server-component>` needs from `stream` to pass on what
// happens to it: its internals, for states, and word of each whole view, with
// what the component listens for, and of each session it picks up again.
type Hooks = {
  internals?: ElementInternals;
  mounted?: (description: Description | undefined) => void;
  resumed?: () => void;
};

function streaming(
  container: Element,
  url: string | URL,
  { flags, csrfToken, effects = {}, heartbeat = 30_000, transport = "websocket" }: StreamOptions,
  hooks: Hooks,
): { close: () => void; post: (message: FromPage) => void } {
  const view = container?.ownerDocument?.defaultView;
  if (!TRANSPORTS.includes(transport)) {
    throw new TypeError(`Jorn: a transport is websocket, sse or polling, not ${transport}`);
  }
  const Socket = view?.WebSocket ?? globalThis.WebSocket;
  const fetch = view?.fetch?.bind(view) ?? globalThis.fetch;
  if (transport === "websocket" ? typeof Socket !== "function" : typeof fetch !== "function") {
    throw new TypeError(`Jorn: stream needs a browser with ${transport === "websocket" ? "WebSocket" : "fetch"}`);
  }
  const address = new URL(url, view?.location?.href);

  let running = true;
  let socket: Link | null = null;
  let session: string | null = null; // The server's name for this page's session, to resume it.
  let seen = 0; // The last message applied, so the server knows what was missed.
  // A patch didn't fit, so patches wait for the whole view, and events, which
  // can't say which view they came from, are dropped.
  let lost = false;
  let attempt = 0;
  let retry: ReturnType<typeof setTimeout> | undefined;
  let connecting: ReturnType<typeof setTimeout> | undefined;
  let pulse: ReturnType<typeof setInterval> | undefined;
  let heard = true;
  let pinged = false;
  let joined = false; // The server said whose session this socket is.

  // Answers to Effect.call go only to the session that asked. Each call gets
  // a number of the page's own, so an answer for a session that's gone can't
  // be taken for a new session's call with the same number. An answer that's
  // ready while the page is away waits, and goes once the server says this
  // socket is its session's again.
  let calls = 0;
  const asked = new Map<number, { session: string | null; call: number }>();
  let held: Answer[] = [];

  const post = (message: FromPage) => {
    if (running && socket?.open) socket.send(JSON.stringify(message));
  };
  const jorn = connect(container, {
    send: (event, field) => lost || post(field ? { event, seen, field } : { event, seen }),
    effects,
    answer,
    // A value that comes while the page is away is sent again with the
    // whole view's contexts.
    context: (value) => joined && post(value),
    // A `<jorn-server-component>`'s states are its own, and it isn't in forms.
    internals: hooks.internals,
    forms: !hooks.internals,
  });
  function answer(reply: Answer) {
    const call = asked.get(reply.call);
    asked.delete(reply.call);
    if (!running || !call || call.session !== session) return;
    const back = { ...reply, call: call.call } as Answer;
    if (joined && socket?.open) post(back);
    else held.push(back);
  }

  // The calls in a message the page is about to apply get its numbers.
  function numberCalls(instructions: Instruction[]) {
    const numbers: number[] = [];
    for (const instruction of instructions) {
      if (instruction.effect !== "call") continue;
      asked.set(++calls, { session, call: instruction.id });
      instruction.id = calls;
      numbers.push(calls);
    }
    return numbers;
  }
  const routes = router(container, post);

  // For CSS: connecting, open, reconnecting or closed.
  const status = (state: string) => container.setAttribute("data-jorn-connection", state);

  function open() {
    status(attempt ? "reconnecting" : "connecting");
    joined = false;
    const hello = JSON.stringify({
      join: {
        protocol: PROTOCOL,
        flags: typeof flags === "function" ? flags() : flags,
        csrfToken,
        session: session ?? undefined,
        seen,
        url: view?.location?.href,
      },
    } satisfies FromPage);
    const on: LinkEvents = {
      open() {
        if (!running || current !== socket) return;
        clearTimeout(connecting);
        status("open");
        attempt = 0;
        heard = true;
        pinged = false;
        clearInterval(pulse);
        // The server can die without closing the connection. A page that has
        // heard nothing for a while asks, and one that gets no answer starts over.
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
      },
      message(message) {
        if (!running || current !== socket) return;
        heard = true;
        pinged = false;
        receive(message);
      },
      close(code, reason) {
        if (current !== socket) return;
        // Refusals won't go differently next time.
        if (code === 1002 || code === 1007 || code === 1008) {
          console.warn(`Jorn: the server turned this page away (${code}${reason ? `: ${reason}` : ""})`);
          stop("closed");
          return;
        }
        drop(current, `the connection closed (${code})`);
      },
    };
    const current = (socket =
      transport === "websocket" ? overWebsocket(Socket, address, hello, on) : overHttp(fetch, address, transport, hello, on));
    // A connection that doesn't open, like a kept-alive one that the network
    // dropped without a word, is given up after two heartbeats, as a quiet
    // open one is.
    clearTimeout(connecting);
    connecting = setTimeout(() => drop(current, "the server didn't answer"), 2 * heartbeat);
  }

  function receive(message: ToPage) {
    if ("session" in message) {
      // A new session: whatever came before is someone else's. The same one
      // again: the answers that waited can go.
      const fresh = message.session !== session;
      if (fresh) {
        seen = 0;
        held = [];
      }
      session = message.session;
      joined = true;
      for (const waiting of held.splice(0)) post(waiting);
      if (!fresh) hooks.resumed?.();
      // A page still waiting for the whole view asks once more on each new
      // connection.
      if (lost && !fresh) post({ remount: true, seen });
      return;
    }
    if ("seq" in message && Number.isInteger(message.seq)) {
      if (message.seq <= seen) return;
      // The numbers count up by one, so a patch past the next one means a
      // message went missing on the way. The page comes back for it, as after
      // a drop. A whole view needs nothing from before it.
      if (message.seq > seen + 1 && !("mount" in message) && !lost && socket) {
        drop(socket, "a message went missing");
        return;
      }
      seen = message.seq;
    }
    if ("mount" in message) lost = false;
    else if (lost) return;
    const numbers = "patches" in message ? numberCalls(message.instructions ?? []) : [];
    try {
      draw(jorn, routes, message, () => post({ painted: true }));
      if ("mount" in message) hooks.mounted?.(message.component);
    } catch (error) {
      // The page and the server disagree about what's on screen. The program
      // sends the whole view, and the calls from this message on again. If
      // the whole view is what didn't fit, asking again would only bring the
      // same one back.
      for (const skipped of numbers) asked.delete(skipped);
      lost = true;
      if ("mount" in message) {
        console.error(`Jorn: the page can't show this view: ${unprefixed(error)}. It waits for the next whole view.`);
      } else {
        console.warn(`Jorn: ${unprefixed(error)}. Asking the server for the whole view.`);
        post({ remount: true, seen });
      }
    }
  }

  // Reconnect, sooner at first and then backing off, with some jitter so a
  // restarted server isn't hit by every page at once.
  function drop(dead: Link, why: string) {
    if (!running || dead !== socket) return;
    socket = null;
    joined = false;
    clearInterval(pulse);
    clearTimeout(connecting);
    dead.close();
    const delay = Math.min(5000, 100 * 2 ** attempt) * (0.5 + Math.random() / 2);
    attempt++;
    status("reconnecting");
    if (attempt === 1) console.warn(`Jorn: ${why}, reconnecting`);
    retry = setTimeout(open, delay);
  }

  function stop(state: string) {
    running = false;
    routes.follow(false);
    clearInterval(pulse);
    clearTimeout(retry);
    clearTimeout(connecting);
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
      jorn.connected(false);
      jorn.unmount();
    },

    post: (message) => joined && post(message),
  };
}

// ---- Transports ----------------------------------------------------------------
//
// A page's connection to its session: a websocket, or HTTP requests for
// server-sent events or long polling. Either way it opens once the page's
// first message, its join, is on its way, carries messages as JSON, and
// closes with a websocket close code that says why.

type Link = {
  /** Whether a message can be sent. */
  readonly open: boolean;
  send(text: string): void;
  /** Close it. 1000 means on purpose, so the server can end the session now. */
  close(code?: number): void;
};

type LinkEvents = {
  open(): void;
  message(message: ToPage): void;
  close(code: number, reason: string): void;
};

function overWebsocket(Socket: typeof WebSocket, address: URL, hello: string, on: LinkEvents): Link {
  const url = new URL(address);
  if (url.protocol === "http:") url.protocol = "ws:";
  if (url.protocol === "https:") url.protocol = "wss:";
  const socket = new Socket(url.href);
  socket.addEventListener("open", () => {
    socket.send(hello);
    on.open();
  });
  socket.addEventListener("message", ({ data }) => {
    const message = parse(data);
    if (message) on.message(message);
  });
  socket.addEventListener("close", ({ code, reason }) => on.close(code, reason));
  return {
    get open() {
      return socket.readyState === socket.OPEN;
    },
    send: (text) => socket.send(text),
    close(code) {
      try {
        if (code === undefined) socket.close();
        else socket.close(code);
      } catch {
        // Already gone.
      }
    },
  };
}

// Server-sent events or long polling. The page joins with a POST and gets a
// link, the server's name for this connection. The server's messages come
// down an event stream, or in answer to polls, and the page's go up in POSTs,
// one at a time so they arrive in order. PROTOCOL.md has the requests.
function overHttp(fetch: typeof globalThis.fetch, address: URL, transport: "sse" | "polling", hello: string, on: LinkEvents): Link {
  const base = new URL(address);
  if (base.protocol === "ws:") base.protocol = "http:";
  if (base.protocol === "wss:") base.protocol = "https:";
  let link: string | null = null; // Known once the server has the join.
  let closed = false;
  let leaving = false; // Closed on purpose, so the session can end now.
  let sending = false;
  const outbox: string[] = [];
  const stop = new AbortController();
  const giveUp = new AbortController(); // For the join, which only a drop gives up.
  // An HTTP client can send a request again when its connection dies before
  // the answer comes. Numbered sends let the server take each once, and a
  // count of the poll answers that held messages tells it if one went missing.
  let sends = 0;
  let answers = 0;

  function request(kind: string, init: RequestInit, counts: Record<string, number> = {}) {
    const url = new URL(base);
    url.searchParams.set("jorn", kind);
    if (link) url.searchParams.set("link", link);
    else url.searchParams.set("transport", transport);
    for (const [name, count] of Object.entries(counts)) url.searchParams.set(name, String(count));
    // A page on another site that the server lets in sends its cookies, as
    // it would with a websocket.
    return fetch(url.href, { credentials: "include", cache: "no-store", ...init });
  }

  function end(code: number, reason: string) {
    if (closed) return;
    closed = true;
    stop.abort();
    on.close(code, reason);
  }

  function goodbye() {
    return request("send", { method: "POST", body: JSON.stringify([{ bye: true }] satisfies FromPage[]), keepalive: true }, { n: ++sends }).catch(() => {});
  }

  // A message for the page, or the server's word that this link is closed.
  function receive(message: unknown) {
    if (closed || typeof message !== "object" || message === null) return;
    const ending = (message as { closed?: { code?: unknown; reason?: unknown } }).closed;
    if (ending) end(typeof ending.code === "number" ? ending.code : 1006, typeof ending.reason === "string" ? ending.reason : "");
    else on.message(message as ToPage);
  }

  async function run() {
    // A page that leaves while it joins still says goodbye once it has its
    // link, so only a drop gives the join up.
    const joining = await request("join", { method: "POST", body: hello, signal: giveUp.signal });
    const answer = await joining.json().catch(() => null);
    if (!joining.ok || typeof answer?.link !== "string") {
      receive(answer?.closed ? answer : { closed: { code: 1006, reason: `the server answered ${joining.status}` } });
      return;
    }
    link = answer.link as string;
    if (closed) {
      if (leaving) goodbye();
      return;
    }
    on.open();
    flush();
    if (transport === "sse") await listen();
    else while (!closed) await poll();
  }

  async function listen() {
    const response = await request("events", { signal: stop.signal });
    if (!response.ok || !response.body) return end(1006, `the server answered ${response.status}`);
    const reader = response.body.getReader();
    const decoder = new TextDecoder();
    let buffer = "";
    for (;;) {
      const { value, done } = await reader.read();
      if (done) break;
      buffer += decoder.decode(value, { stream: true });
      // An event ends with a blank line. Its data lines hold a message, and
      // lines that start with a colon are comments, to keep it open.
      for (let at = buffer.indexOf("\n\n"); at >= 0; at = buffer.indexOf("\n\n")) {
        const data = buffer
          .slice(0, at)
          .split("\n")
          .filter((line) => line.startsWith("data:"))
          .map((line) => line.slice(line.startsWith("data: ") ? 6 : 5))
          .join("\n");
        buffer = buffer.slice(at + 2);
        if (data) receive(parse(data));
      }
    }
    end(1006, "the event stream ended");
  }

  async function poll() {
    const response = await request("poll", { signal: stop.signal }, { got: answers });
    if (!response.ok) return end(1006, `the server answered ${response.status}`);
    const messages = await response.json();
    if (!Array.isArray(messages)) return;
    if (messages.length > 0) answers++;
    for (const message of messages) receive(message);
  }

  async function flush() {
    if (sending || closed || !link || outbox.length === 0) return;
    sending = true;
    // Up to 16 KiB of messages at a time, or one bigger one, so that the
    // server's limit on a message's size doesn't turn away a batch of small ones.
    let count = 1;
    for (let size = outbox[0].length; count < outbox.length && size + outbox[count].length <= 16_384; count++) size += outbox[count].length;
    const body = `[${outbox.splice(0, count).join(",")}]`;
    const response = await request("send", { method: "POST", body, signal: stop.signal }, { n: ++sends }).catch(() => null);
    // Gone: the server is done with this link, and its event stream or poll
    // says why.
    if (response?.status === 410) return;
    if (!response?.ok) return end(1006, response ? `the server answered ${response.status}` : "a message couldn't be sent");
    sending = false;
    flush();
  }

  run().catch(() => end(1006, "the connection failed"));

  return {
    get open() {
      return link !== null && !closed;
    },
    send(text) {
      if (closed) return;
      outbox.push(text);
      flush();
    },
    close(code) {
      if (closed) return;
      closed = true;
      leaving = code === 1000;
      if (!leaving) giveUp.abort();
      // The goodbye goes first. A server that saw the event stream or poll
      // end before it would wait for the page to come back.
      if (link && leaving) goodbye().finally(() => stop.abort());
      else stop.abort();
    },
  };
}

// A message from the server. One that isn't JSON is a bug somewhere, so say so
// and skip it.
function parse(text: string): ToPage | null {
  try {
    return JSON.parse(text);
  } catch {
    console.warn("Jorn: the server sent something that isn't JSON");
    return null;
  }
}

// ---- Components --------------------------------------------------------------

/**
 * Define a custom element for a component made with `Jorn.component`:
 *
 *   import { register } from "./jorn.js";
 *
 *   await register(Elm.Counter, "my-counter", {
 *     effects: { copy: (text) => ... },        // for Effect.client and Effect.call
 *   });
 *
 *   // <my-counter count="5"></my-counter>
 *
 * Every element with that name runs its own copy of the program, from when
 * it's first added to the page, with its view in the element's shadow root.
 * Its attributes, properties, lifecycle and form become messages for the
 * component's handlers. `effects`, `ports` and `strict` are as for `start`,
 * for every element.
 *
 * The program describes itself first, without starting, since some of that
 * has to be fixed before there's an element. So the element is defined a
 * moment later, when the promise resolves. Elements already in the page
 * start then, and one with a declarative shadow root, as
 * `Component.prerender` writes it, takes over the view in it.
 *
 * Throws if the name isn't a custom element name, like `my-counter`, or is
 * defined already. Rejects if the program isn't a component.
 */
export function register(
  program: Program,
  name: string,
  options: { effects?: Record<string, ClientEffect>; ports?: PortNames; strict?: boolean; window?: Window & typeof globalThis } = {},
): Promise<void> {
  const view = options.window ?? (globalThis as unknown as Window & typeof globalThis);
  const registry = view.customElements;
  if (!registry) throw new TypeError("Jorn: register needs a browser with custom elements");
  if (!/^[a-z][^A-Z]*-/.test(name) || RESERVED_NAMES.has(name)) {
    throw new SyntaxError(`Jorn: ${JSON.stringify(name)} isn't a custom element name, which is lowercase, starts with a letter and has a dash`);
  }
  let pending = registering.get(registry);
  if (!pending) registering.set(registry, (pending = new Set()));
  if (registry.get(name) || pending.has(name)) throw new Error(`Jorn: ${name} is already defined`);
  pending.add(name);
  return describe(program, options.ports ?? {})
    .then((description) => registry.define(name, componentElement(view, program, description, options)))
    .finally(() => pending.delete(name));
}

// Names the HTML standard keeps for itself.
const RESERVED_NAMES = new Set(["annotation-xml", "color-profile", "font-face", "font-face-src", "font-face-uri", "font-face-format", "font-face-name", "missing-glyph"]);

// Names `register` is defining, waiting for their programs to describe
// themselves.
const registering = new WeakMap<CustomElementRegistry, Set<string>>();

// Ask a component's program what its element passes on, without starting it.
function describe(program: Program, { toJorn = "toJorn", fromJorn = "fromJorn" }: PortNames): Promise<Description> {
  return new Promise((resolve, reject) => {
    const app = program.init({ node: NOWHERE, flags: [{} satisfies Details, null] });
    const out = app.ports?.[toJorn];
    const into = app.ports?.[fromJorn];
    if (!out?.subscribe || !into?.send) {
      throw new TypeError(`Jorn: register needs a program with ports called ${toJorn} and ${fromJorn}`);
    }
    function listen(message: FromProgram) {
      if (!("component" in message)) return;
      out?.unsubscribe(listen);
      into?.send({ shutdown: true } satisfies ToProgram);
      if (message.component) resolve(message.component);
      else reject(new TypeError("Jorn: register needs a program made with Jorn.component"));
    }
    out.subscribe(listen);
    into.send({ describe: true } satisfies ToProgram);
  });
}

// The class of a component's elements.
function componentElement(
  view: Window & typeof globalThis,
  program: Program,
  { attributes, properties, formAssociated, openShadowRoot, delegatesFocus, adoptStyles }: Description,
  options: { effects?: Record<string, ClientEffect>; ports?: PortNames; strict?: boolean },
) {
  const component = class extends view.HTMLElement {
    static observedAttributes = attributes;
    static formAssociated = formAssociated;

    #internals: ElementInternals;
    #root: ShadowRoot;
    #app: ReturnType<typeof launch> | null = null;
    #early: ToProgram[] = []; // What happened before the program started.
    #values = new Map<string, unknown>(); // The properties' values.

    constructor() {
      super();
      this.#internals = this.attachInternals();
      // A declarative shadow root, from HTML, holds the first view already.
      this.#root = this.#internals.shadowRoot ?? this.attachShadow({ mode: openShadowRoot ? "open" : "closed", delegatesFocus });
      // A property set before the element was defined is the element's own,
      // and hides the setter. Set it again.
      const own = this as unknown as Properties;
      for (const name of properties) {
        if (!Object.hasOwn(this, name)) continue;
        const value = own[name];
        delete own[name];
        own[name] = value;
      }
    }

    connectedCallback() {
      if (this.#app) {
        this.#app.jorn.connected(true);
      } else {
        if (adoptStyles) void adoptStylesheets(this.#root);
        this.#app = launch(program, this.#root, options, this.#internals, this.#early.splice(0));
      }
      this.#tell({ lifecycle: "connect" });
    }

    disconnectedCallback() {
      this.#app?.jorn.connected(false);
      this.#tell({ lifecycle: "disconnect" });
    }

    // Moved with moveBefore: still in the page, and nothing changes for it.
    connectedMoveCallback() {}

    adoptedCallback() {
      if (adoptStyles) void adoptStylesheets(this.#root);
      this.#tell({ lifecycle: "adopt" });
    }

    attributeChangedCallback(name: string, _before: string | null, after: string | null) {
      this.#tell({ attribute: { name, value: after } });
    }

    formResetCallback() {
      this.#tell({ formReset: true });
    }

    formStateRestoreCallback(state: unknown, mode: string) {
      if (typeof state !== "string") return;
      this.#tell(mode === "autocomplete" ? { formAutofill: state } : { formRestore: state });
    }

    formDisabledCallback(disabled: boolean) {
      this.#tell({ formDisabled: disabled });
    }

    [GET_PROPERTY](name: string) {
      return this.#values.get(name);
    }

    [SET_PROPERTY](name: string, value: unknown) {
      this.#values.set(name, value);
      this.#tell({ property: { name, value: value === undefined ? null : value } });
    }

    #tell(message: ToProgram) {
      // Only what the element starts with matters before the program runs.
      if (this.#app) this.#app.tell(message);
      else if ("attribute" in message || "property" in message) this.#early.push(message);
    }
  };
  for (const name of properties) {
    // Its own callbacks can't be properties too. What it inherits, like
    // `title`, can, as on any custom element.
    if (Object.hasOwn(component.prototype, name) || isPrototypeKey(name)) {
      console.warn(`Jorn: a component's element can't have a property called ${JSON.stringify(name)}`);
      continue;
    }
    Object.defineProperty(component.prototype, name, {
      get(this: InstanceType<typeof component>) {
        return this[GET_PROPERTY](name);
      },
      set(this: InstanceType<typeof component>, value: unknown) {
        this[SET_PROPERTY](name, value);
      },
      configurable: true,
      enumerable: true,
    });
  }
  return component;
}

const GET_PROPERTY = Symbol("get a component's property");
const SET_PROPERTY = Symbol("set a component's property");

// Give a component's shadow root the page's stylesheets, as copies, since a
// stylesheet from the page can't be shared. One from another site can only be
// read with CORS. Stylesheets still loading are waited for.
const copies = new WeakMap<CSSStyleSheet, CSSStyleSheet>();

async function adoptStylesheets(root: ShadowRoot) {
  const doc = root.host.ownerDocument;
  const Sheet = doc.defaultView?.CSSStyleSheet;
  if (!Sheet || !("adoptedStyleSheets" in root)) return;
  const loading = [...doc.querySelectorAll<HTMLLinkElement>("link[rel~=stylesheet]")]
    .filter((link) => !link.sheet)
    .map((link) => new Promise((done) => {
      link.addEventListener("load", done, { once: true });
      link.addEventListener("error", done, { once: true });
    }));
  await Promise.all(loading);
  const sheets: CSSStyleSheet[] = [...doc.adoptedStyleSheets];
  for (const sheet of doc.styleSheets) {
    let copy = copies.get(sheet);
    if (!copy) {
      copy = new Sheet({ baseURL: sheet.href ?? undefined, media: sheet.media.mediaText });
      try {
        copyRules(sheet, copy);
      } catch {
        console.warn(`Jorn: a component can't adopt ${sheet.href ?? "a stylesheet"} from another site without CORS: give its <link> a crossorigin attribute`);
        continue;
      }
      copies.set(sheet, copy);
    }
    sheets.push(copy);
  }
  root.adoptedStyleSheets = sheets;
}

// A copy can't have `@import` rules, so it gets the rules they import.
// Reading the rules of a stylesheet from another site throws without CORS.
function copyRules(from: CSSStyleSheet, into: CSSStyleSheet) {
  for (const rule of from.cssRules) {
    const imported = (rule as CSSImportRule).styleSheet;
    if (imported) {
      copyRules(imported, into);
      continue;
    }
    try {
      into.insertRule(rule.cssText, into.cssRules.length);
    } catch {
      // One a constructed stylesheet can't hold, like `@namespace`.
    }
  }
}

/**
 * Define `<jorn-server-component>`, the element `Jorn.ServerComponent.element`
 * makes, so that a page can hold server components:
 *
 *   <jorn-server-component route="/chat"></jorn-server-component>
 *
 * Each one streams the component at its `route` into itself while it's in
 * the document, sending its `flags` attribute (JSON) and `csrf-token`
 * attribute when it connects. Its `transport` attribute is `websocket`, the
 * default, `sse` or `polling`, as for `stream`. Moving it keeps the
 * connection. `effects` are the functions every component's `Effect.client`
 * and `Effect.call` can call.
 *
 * Changing `route`, `flags`, `csrf-token` or `transport` reconnects, which
 * starts a new session. Only the first call defines the element, so call it
 * before anything else does if you have effects to give it.
 *
 * A component made with `Jorn.component` gets the element's other
 * attributes and properties that it listens for: their values whenever it
 * shows a whole view, and every change after. Its states are the element's.
 */
export function defineServerComponent({
  effects = {},
  window = globalThis as unknown as Window & typeof globalThis,
}: { effects?: Record<string, ClientEffect>; window?: Window & typeof globalThis } = {}): void {
  const registry = window.customElements;
  if (!registry) throw new TypeError("Jorn: defineServerComponent needs a browser with custom elements");
  if (registry.get("jorn-server-component")) return;

  registry.define(
    "jorn-server-component",
    class extends window.HTMLElement {
      static observedAttributes = ["route", "flags", "csrf-token", "transport"];
      #app: ReturnType<typeof streaming> | null = null;
      #internals = this.attachInternals();
      #watched = new Set<string>(); // The component's attributes.
      #values = new Map<string, unknown>(); // Its properties.
      #observer: MutationObserver | null = null;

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

      attributeChangedCallback(_name: string, before: string | null, after: string | null) {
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
        let flags: unknown;
        const json = this.getAttribute("flags");
        if (json !== null) {
          try {
            flags = JSON.parse(json);
          } catch {
            console.warn("Jorn: a <jorn-server-component>'s flags aren't JSON");
          }
        }
        let transport = (this.getAttribute("transport") ?? "websocket") as Transport;
        if (!TRANSPORTS.includes(transport)) {
          console.warn(`Jorn: a <jorn-server-component>'s transport is websocket, sse or polling, not ${transport}`);
          transport = "websocket";
        }
        this.#app = streaming(
          this,
          route,
          { flags, csrfToken: this.getAttribute("csrf-token") ?? undefined, effects, transport },
          {
            internals: this.#internals,
            mounted: (description) => this.#listen(description),
            resumed: () => this.#sendAll(),
          },
        );
      }

      #close() {
        this.#app?.close();
        this.#app = null;
      }

      // A whole view says what the component listens for. Watch those, and
      // send what they are now, which is news to a new session and catches
      // up one that missed changes.
      #listen(description: Description | undefined) {
        this.#watched = new Set(description?.attributes ?? []);
        if (this.#watched.size && !this.#observer) {
          const Observer = window.MutationObserver;
          this.#observer = new Observer((records) => {
            for (const { attributeName: name } of records) {
              if (name && this.#watched.has(name)) this.#app?.post({ attribute: { name, value: this.getAttribute(name) } });
            }
          });
          this.#observer.observe(this, { attributes: true });
        }
        const own = this as unknown as Properties;
        for (const name of description?.properties ?? []) {
          if (this.#values.has(name) || isPrototypeKey(name)) continue;
          // Set before the description came, as the element's own.
          this.#values.set(name, own[name]);
          delete own[name];
          Object.defineProperty(this, name, {
            get: () => this.#values.get(name),
            set: (value: unknown) => {
              this.#values.set(name, value);
              this.#app?.post({ property: { name, value: value === undefined ? null : value } });
            },
            configurable: true,
            enumerable: true,
          });
        }
        this.#sendAll();
      }

      #sendAll() {
        for (const name of this.#watched) {
          if (this.hasAttribute(name)) this.#app?.post({ attribute: { name, value: this.getAttribute(name) } });
        }
        for (const [name, value] of this.#values) {
          if (value !== undefined) this.#app?.post({ property: { name, value } });
        }
      }
    },
  );
}

type Router = ReturnType<typeof router>;

// What both modes do with a message from the program: mount it, or apply
// its patches and then its instructions, and say so if it asked. A program
// with URL routing also sets the title and changes the address.
// The node a program in the page starts on: what the container already holds,
// if that's one element or one piece of text, like a page from `jorn build`.
// Comments and blank text around it go. Anything else is cleared away, and
// the program starts on an empty text node.
function rootOf(container: Element | ShadowRoot, doc: Document): ChildNode {
  for (const node of [...container.childNodes]) {
    if (node.nodeType === 8 || (isTextNode(node) && !node.data.trim() && container.childNodes.length > 1)) node.remove();
  }
  const kids = container.childNodes;
  if (kids.length === 1 && (isElement(kids[0]) || isTextNode(kids[0]))) {
    // elm/virtual-dom would keep comments inside as text it can't show.
    if (isElement(kids[0])) removeComments(kids[0], doc);
    return kids[0];
  }
  container.replaceChildren();
  const empty = doc.createTextNode("");
  container.appendChild(empty);
  return empty;
}

function removeComments(root: Element, doc: Document) {
  const walker = doc.createTreeWalker(root, 128);
  const comments: ChildNode[] = [];
  while (walker.nextNode()) comments.push(walker.currentNode as ChildNode);
  for (const comment of comments) comment.parentNode?.removeChild(comment);
}

type Typed = [Element, "value" | "checked" | "selected", unknown][];

// What someone typed, checked or chose before the program started, which
// the program's first view would otherwise put back to what the HTML says.
function typedInto(root: ChildNode): Typed {
  const typed: Typed = [];
  if (!isElement(root)) return typed;
  for (const el of [root, ...root.querySelectorAll("input, textarea, select, option")]) {
    const field = el as HTMLInputElement & HTMLOptionElement;
    if (el.namespaceURI !== XHTML) continue;
    if (el.localName === "input" || el.localName === "textarea") {
      if (field.value !== field.defaultValue) typed.push([el, "value", field.value]);
      if (el.localName === "input" && field.checked !== field.defaultChecked) typed.push([el, "checked", field.checked]);
    } else if (el.localName === "option" && field.selected !== field.defaultSelected) {
      typed.push([el, "selected", field.selected]);
    }
  }
  return typed;
}

function restoreTyped(typed: Typed) {
  for (const [el, name, value] of typed) if (el.isConnected) (el as unknown as Record<string, unknown>)[name] = value;
}

// The two properties a program's view sets through, on every element of the
// window's.
function installSetters(view: (Window & typeof globalThis) | null) {
  const proto = view?.Element?.prototype;
  if (!proto || Object.hasOwn(proto, RAW_HTML)) return;
  const pristine = new Map<string, Element>();

  // An element's properties, all together, as the patcher sets them. One the
  // element won't take, like a read-only one, a file input's value, or one
  // whose setter throws, stays as it was and is reported, and the rest of the
  // view still goes on the page. A field's value or checked state is put back
  // to what the view says when `update` turned the user's change down. A
  // property the view no longer sets goes back to what a fresh element has,
  // unless an attribute of the same name says otherwise.
  Object.defineProperty(proto, PROPERTIES, {
    configurable: true,
    set(this: Element & { [PROPERTIES_SET]?: Record<string, unknown> }, wanted: unknown) {
      // elm/virtual-dom sets it to undefined once the view sets none.
      const given = (wanted !== null && typeof wanted === "object" ? wanted : {}) as Record<string, unknown>;
      const before = this[PROPERTIES_SET] ?? {};
      const el = properties(this);
      for (const name of Object.keys(before)) {
        if (Object.hasOwn(given, name) || isPrototypeKey(name) || setsHtml(name)) continue;
        const key = `${this.namespaceURI} ${this.localName}`;
        let fresh = pristine.get(key);
        if (!fresh && !this.localName.includes("-")) {
          fresh = this.ownerDocument.createElementNS(this.namespaceURI, this.localName);
          pristine.set(key, fresh);
        }
        if (!fresh || !(name in fresh)) continue;
        const reset = this.hasAttribute(name)
          ? typeof properties(fresh)[name] === "boolean"
            ? true
            : this.getAttribute(name)
          : properties(fresh)[name];
        set(this, name, reset);
      }
      for (const name of Object.keys(given)) {
        if (isPrototypeKey(name) || setsHtml(name)) continue;
        const value = given[name];
        const live = name === "value" || name === "checked" || name === "selected";
        if (live ? el[name] === value : Object.hasOwn(before, name) && before[name] === value) continue;
        set(this, name, value);
      }
      this[PROPERTIES_SET] = given;
    },
  });

  function set(el: Element, name: string, value: unknown) {
    try {
      properties(el)[name] = value;
    } catch (error) {
      console.warn(`Jorn: a ${el.localName} element wouldn't take ${JSON.stringify(name)}: ${messageOf(error)}`);
    }
  }

  // elm/virtual-dom won't set `innerHTML`, so raw HTML from
  // `Element.unsafeHtml` and the like comes as this property, which sets it.
  Object.defineProperty(proto, RAW_HTML, {
    configurable: true,
    // After the rest of the change: taking over a page's HTML, elm/virtual-dom
    // removes the children it doesn't know of after setting this.
    set(this: Element & { [RAW_HTML_PENDING]?: string }, html: unknown) {
      if (typeof html !== "string") return;
      this[RAW_HTML_PENDING] = html;
      queueMicrotask(() => {
        if (this[RAW_HTML_PENDING] === html && this.innerHTML !== html) this.innerHTML = html;
      });
    },
  });
}

const RAW_HTML = "jornRawHtml";
const PROPERTIES = "jornProperties";
const PROPERTIES_SET = Symbol("jorn properties");
const RAW_HTML_PENDING = Symbol("jorn raw HTML");

function draw(jorn: Patcher, routes: Router, message: FromProgram | ToPage, painted: () => void) {
  if ("mount" in message) {
    jorn.mount(message.mount);
    jorn.contexts(message.contexts ?? { provide: {}, subscribe: [] });
    routes.follow(message.routing === true);
  }
  if ("patches" in message) {
    jorn.patch(message.patches);
    jorn.run(message.instructions ?? []);
  }
  if ("title" in message && typeof message.title === "string") routes.title(message.title);
  if (("mount" in message || "patches" in message) && message.painted) painted();
  if ("navigate" in message) routes.navigate(message.navigate);
  if ("handled" in message) jorn.handled(message.handled);
}

// The page's side of URL routing, for apps made with
// Jorn.Navigation.application. Once the program says it routes, clicks on
// links in the container and the browser's back and forward buttons become
// messages, and the program's navigation changes the address. The page
// reports every change of address, so the URL the program sees is always the
// browser's.
function router(container: Element | ShadowRoot, send: (message: { url: string } | { link: string }) => void) {
  const doc = (isShadowRoot(container) ? container.host : container).ownerDocument;
  const view = doc.defaultView;
  let following = false;

  const report = () => {
    if (view) send({ url: view.location.href });
  };

  // The clicks a browser would follow in this tab, like elm/browser: not
  // with a modifier key, not to another frame or a download, and not ones a
  // handler already took care of.
  function click(event: Event) {
    const mouse = event as MouseEvent;
    if (mouse.defaultPrevented || mouse.button !== 0) return;
    if (mouse.ctrlKey || mouse.metaKey || mouse.shiftKey || mouse.altKey) return;
    const link = (mouse.target as Element | null)?.closest?.("a[href]");
    if (!link || !container.contains(link)) return;
    if (link.getAttribute("target") || link.hasAttribute("download")) return;
    // A server component inside the app has links of its own.
    for (let node = link.parentNode; node && node !== container; node = node.parentNode) {
      if ((node as Element).localName === "jorn-server-component") return;
    }
    mouse.preventDefault();
    const href = link.getAttribute("href") ?? "";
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
    follow(yes: boolean) {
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

    title(text: string) {
      doc.title = text;
    },

    navigate(instruction: Navigate) {
      if (!view) return;
      try {
        if ("push" in instruction && typeof instruction.push === "string") {
          view.history.pushState(null, "", instruction.push);
          report();
        } else if ("replace" in instruction && typeof instruction.replace === "string") {
          view.history.replaceState(null, "", instruction.replace);
          report();
        } else if ("go" in instruction && Number.isInteger(instruction.go)) {
          // popstate reports where it lands.
          view.history.go(instruction.go);
        } else if ("load" in instruction && typeof instruction.load === "string") {
          // It would run script in this page, as a link with one would.
          if (isScriptUrl(instruction.load)) console.warn("Jorn: won't load a javascript: or data:text/html address");
          else view.location.assign(instruction.load);
        } else if ("reload" in instruction && typeof instruction.reload === "boolean") {
          // Firefox reads the argument as "skip the cache". Others ignore it.
          (view.location.reload as (skipCache?: boolean) => void)(instruction.reload);
        }
      } catch (error) {
        // pushState refuses an address on another site.
        console.warn(`Jorn: couldn't change the address: ${(error as Error).message}`);
      }
    },
  };
}

// A program's ports apart from the two Jorn talks to it on.
function otherPorts(ports: Ports, toJorn: string, fromJorn: string): Ports {
  return Object.fromEntries(Object.entries(ports).filter(([name]) => name !== toJorn && name !== fromJorn));
}

// Copy the requested dotted fields (like "target.value") off an event into
// plain JSON, keeping their nesting.
function pick(event: Event, include: readonly string[]): Record<string, unknown> {
  const out: Record<string, unknown> = {};
  for (const dotted of include) {
    const keys = dotted.split(".");
    if (keys.some(isPrototypeKey)) continue;
    let value: unknown = event;
    for (const key of keys) {
      value = value == null ? undefined : (value as Record<string, unknown>)[key];
    }
    if (value === undefined || typeof value === "function") continue;

    let target = out;
    for (const key of keys.slice(0, -1)) {
      if (typeof target[key] !== "object" || target[key] === null) target[key] = {};
      target = target[key] as Record<string, unknown>;
    }
    target[keys[keys.length - 1]] = toJson(value);
  }
  return out;
}

// The fields the event's form would submit, as [name, value] pairs, with the
// button that submitted it. Files can't be sent as text, so they're left out.
function formFields(event: Event): [string, string][] {
  const target = event.target as (Element & { form?: HTMLFormElement | null }) | null;
  const form = target?.nodeName === "FORM" ? (target as HTMLFormElement) : target?.form;
  if (!form) return [];
  const FormDataOf = form.ownerDocument.defaultView?.FormData ?? globalThis.FormData;
  const data = new FormDataOf(form);
  const submitter = (event as SubmitEvent).submitter as HTMLButtonElement | null | undefined;
  if (submitter?.name && submitter.form === form) data.append(submitter.name, submitter.value);
  const fields: [string, string][] = [];
  for (const [name, value] of data) if (typeof value === "string") fields.push([name, value]);
  return fields;
}

function isShadowRoot(node: unknown): node is ShadowRoot {
  return typeof node === "object" && node !== null && (node as { nodeType?: number }).nodeType === 11 && (node as ShadowRoot).host?.nodeType === 1;
}

function isElement(node: ChildNode | ParentNode): node is Element {
  return node.nodeType === 1;
}

function isTextNode(node: ChildNode): node is Text {
  return node.nodeType === 3;
}

function isTextOrElement(node: ChildNode) {
  return node.nodeType === 1 || node.nodeType === 3;
}

function isBlank(node: ChildNode) {
  return isTextNode(node) && !/[^ \t\n\f\r]/.test(node.data);
}

// What a call gave back, as the program will see it: what JSON.stringify
// makes of it, which is null for undefined.
function returned(id: number, name: string, value: unknown): Answer {
  try {
    const json = JSON.stringify(value);
    return { call: id, value: json === undefined ? null : JSON.parse(json) };
  } catch (error) {
    return { call: id, error: `what ${name} gave back can't be sent as JSON: ${messageOf(error)}` };
  }
}

// An exception from the page's own code, or from a program's update, that
// mustn't stop what Jorn is doing: thrown into Elm's scheduler, it would stop
// every program compiled into the same file. So it's reported the way the
// browser reports one nobody caught.
function reportError(doc: Document, error: unknown) {
  const view = doc.defaultView as (Window & { reportError?: (error: unknown) => void }) | null;
  if (typeof view?.reportError === "function") view.reportError(error);
  else
    (view ?? globalThis).setTimeout(() => {
      throw error;
    }, 0);
}

// The message of an error that may be the patcher's own, without its "Jorn: ".
function unprefixed(error: unknown) {
  return messageOf(error).replace(/^Jorn: /, "");
}

// An error's message, from any realm, or whatever was thrown, as text.
function messageOf(error: unknown): string {
  if (typeof error === "string") return error;
  if (error !== null && typeof error === "object" && typeof (error as { message?: unknown }).message === "string") {
    return (error as { message: string }).message;
  }
  try {
    return JSON.stringify(error) ?? String(error);
  } catch {
    return String(error);
  }
}

// Nothing a view sets runs JavaScript, whoever built it: the program leaves
// these out too (Jorn.Internal.Vdom), and this follows the same rules.
// Attributes named `on...` hold script, and so will any handler a browser adds
// later. Properties named `on...` are fine, since JSON can't be a function.
function runsScript(name: string) {
  return name.slice(0, 2).toLowerCase() === "on";
}

// These put HTML on the page unchecked, which only a raw element does.
function setsHtml(name: string) {
  return name === "innerHTML" || name === "outerHTML";
}

// Attributes that take a URL the browser can follow or load, and the SVG
// animation attributes `from`, `to` and `by`, which can set one.
const URL_NAMES = new Set([
  "action", "background", "by", "cite", "codebase", "data", "dynsrc", "formaction", "from", "href",
  "icon", "longdesc", "lowsrc", "manifest", "ping", "poster", "src", "to", "xlink:href",
]);

// A `javascript:` or `data:text/html` URL runs script where it's followed.
// Browsers ignore control characters and case in a URL's scheme, so this does
// too, and spaces with them. 15 characters are enough to tell.
function isScriptUrl(url: string) {
  let scheme = "";
  for (let i = 0; i < url.length && scheme.length < 15; i++) if (url.charCodeAt(i) > 0x20) scheme += url[i];
  scheme = scheme.toLowerCase();
  return scheme.startsWith("javascript:") || scheme.startsWith("data:text/html");
}

// A value that would run script becomes "". An SVG animation's `values` is a
// list separated by semicolons, any of which it can set, and its
// `attributeName` mustn't animate a handler.
function safeAttribute(name: string, value: string) {
  const lower = name.toLowerCase();
  const runs =
    lower === "values" ? value.split(";").some(isScriptUrl)
    : lower === "attributename" ? runsScript(value.trim())
    : URL_NAMES.has(lower) && isScriptUrl(value);
  return runs ? "" : value;
}

// Elements have properties for the URL attributes, like an `a`'s `href`.
function safeProperty(name: string, value: unknown) {
  return typeof value === "string" && URL_NAMES.has(name.toLowerCase()) && isScriptUrl(value) ? "" : value;
}

// An HTML `script`, whatever the case of its tag when it's made the way
// `createElement` makes it, or an SVG one.
function isScript(node: NodeElement) {
  if (!node.namespace) return node.tag.toLowerCase() === "script";
  return (node.namespace === XHTML || node.namespace === SVG) && node.tag === "script";
}

// Property names and event fields come off the wire. These would lead to an
// object's prototype instead of one of its own fields, so they're ignored.
function isPrototypeKey(key: string) {
  return key === "__proto__" || key === "constructor" || key === "prototype";
}

// What JSON makes of a value, so an event is the same here as on a server.
function toJson(value: unknown): unknown {
  if (typeof value === "number") return Number.isFinite(value) ? value : null;
  if (value === null || typeof value !== "object") return value;
  try {
    return JSON.parse(JSON.stringify(value));
  } catch {
    return null;
  }
}
