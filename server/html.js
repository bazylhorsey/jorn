// A view from the wire (PROTOCOL.md) as an HTML string, for the first load of
// a page. It's the server's side of hydration: the page shows this HTML
// straight away, and `start` or `stream` in client/jorn.js adopts it when the
// app starts, keeping every node that fits.
//
// It follows `Element.toString` in Elm: properties don't appear, except the
// three the browser reflects into attributes, a textarea's value is its
// content, text in `script` and `style` isn't escaped, and tag and attribute
// names the browser would refuse are left out. Elements other than HTML's
// void ones always get a closing tag, since a self-closing tag only closes
// inside `<svg>` or `<math>`.

const VOID = new Set(["area", "base", "br", "col", "embed", "hr", "img", "input", "link", "meta", "source", "track", "wbr"]);

/**
 * The HTML for a node from a `mount`.
 *
 * @param {object} node
 * @returns {string}
 */
export function toHtml(node) {
  const out = [];
  write(node, out, false);
  return out.join("");
}

function write(node, out, rawText) {
  if (typeof node.text === "string") {
    out.push(rawText ? node.text.replaceAll("</", "<\\/") : escapeText(node.text));
    return;
  }
  const tag = node.tag;
  if (!validTag(tag)) return;
  const html = !node.namespace;
  const attrs = reflected(node);
  let children = node.children ?? [];
  if (html && tag === "textarea" && Object.hasOwn(attrs, "value")) {
    children = [{ text: attrs.value }];
    delete attrs.value;
  }
  out.push(`<${tag}`);
  for (const name of Object.keys(attrs).sort()) {
    if (validAttributeName(name)) out.push(` ${name}="${escapeAttribute(attrs[name])}"`);
  }
  out.push(">");
  if (html && VOID.has(tag)) return;
  if (typeof node.html === "string") {
    out.push(node.html);
  } else {
    const childRaw = html && (tag === "script" || tag === "style");
    for (const child of children) write(child, out, childRaw);
  }
  out.push(`</${tag}>`);
}

// defaultValue, defaultChecked and defaultSelected show in HTML as the
// attributes they start, unless the attribute is set too.
function reflected(node) {
  const attrs = { ...node.attrs };
  const props = node.props ?? {};
  if (typeof props.defaultValue === "string" && !Object.hasOwn(attrs, "value")) attrs.value = props.defaultValue;
  if (props.defaultChecked === true && !Object.hasOwn(attrs, "checked")) attrs.checked = "";
  if (props.defaultSelected === true && !Object.hasOwn(attrs, "selected")) attrs.selected = "";
  return attrs;
}

function escapeText(text) {
  return text.replace(/[&<> ]/g, (c) => ({ "&": "&amp;", "<": "&lt;", ">": "&gt;", " ": "&nbsp;" })[c]);
}

function escapeAttribute(value) {
  return String(value).replace(/[&"<> ]/g, (c) => ({ "&": "&amp;", '"': "&quot;", "<": "&lt;", ">": "&gt;", " ": "&nbsp;" })[c]);
}

function validTag(tag) {
  return typeof tag === "string" && /^[a-zA-Z]/.test(tag) && !/[\x00-\x20\x7f"'<>/=]/.test(tag);
}

function validAttributeName(name) {
  return name.length > 0 && !/[\x00-\x20\x7f"'<>/=]/.test(name);
}
