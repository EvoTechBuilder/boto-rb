  var $ = function (selector, scope) { return (scope || document).querySelector(selector); };
  var $$ = function (selector, scope) { return Array.prototype.slice.call((scope || document).querySelectorAll(selector)); };

  var root = document.getElementById("monitor-view");
  var content = $("[data-content]", root);
  var base = root.dataset.base;
  var production = root.dataset.env === "production";
  // The subtabs each service lists (the panel's tabs); a service without a list keeps every subtab.
  var subtabs = JSON.parse(root.dataset.subtabs || "{}");
  var state = { period: DEFAULT_PERIOD, service: null, sub: DEFAULT_SUB, traceId: null };
  var sequence = 0;

  // Adds children to a node: strings become text nodes, arrays are flattened, null and false are skipped.
  function append(node, items) {
    (Array.isArray(items) ? items : [items]).forEach(function (item) {
      if (item == null || item === false) return;
      if (Array.isArray(item)) append(node, item);
      else node.appendChild(item instanceof Node ? item : document.createTextNode(String(item)));
    });
    return node;
  }

  function fill(node, children) {
    node.replaceChildren();
    return append(node, children);
  }

  function setProp(node, key, value) {
    if (value == null) return;
    if (key === "className") node.className = value;
    else if (key === "onclick") node.addEventListener("click", value);
    else if (key === "hidden") node.hidden = value;
    else node.setAttribute(key, value);
  }

  function el(tag, props, children) {
    var node = document.createElement(tag);
    Object.keys(props || {}).forEach(function (key) { setProp(node, key, props[key]); });
    return append(node, children);
  }

  function svg(tag, attrs, children) {
    var node = document.createElementNS(SVG_NS, tag);
    Object.keys(attrs || {}).forEach(function (key) { node.setAttribute(key, attrs[key]); });
    return append(node, children);
  }

  function note(text) { return el("p", { className: "note" }, text); }

  function card(title, hint, body) {
    return el("div", { className: "card" }, [
      el("div", { className: "card__head" }, [el("h2", { className: "card__title" }, title), el("span", { className: "muted" }, hint)]),
      body
    ]);
  }

  function grid(headers, rows, className) {
    var head = el("thead", null, el("tr", null, headers.map(function (header) {
      return el("th", { className: header[1] ? "num" : null }, header[0]);
    })));
    return el("div", { className: "table-wrap" }, el("table", { className: className }, [head, el("tbody", null, rows)]));
  }

  function row(cells, onclick, selected) {
    var classes = [onclick ? "clickable" : "", selected ? "selected" : ""].join(" ").trim();
    return el("tr", { className: classes, onclick: onclick }, cells);
  }

  function cell(content, className) { return el("td", { className: className }, content); }

