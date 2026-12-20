import { test } from "node:test";
import assert from "node:assert/strict";
import { esc, attr, boolAttr, classAttr, styleAttr, localsAttr } from "../../../assets/boto-web/template/html.js";
import { D } from "../../../assets/boto-web/template/decimal.js";

test("esc escapes the characters ERB::Util.html_escape escapes", () => {
  assert.equal(esc("<script>\"a\" & 'b'</script>"), "&lt;script&gt;&quot;a&quot; &amp; &#39;b&#39;&lt;/script&gt;");
  assert.equal(esc(null), "");
  assert.equal(esc(false), "false");
  assert.equal(esc(D.from("12.50")), "12.5");
});

test("attr omits nil and false, writes true, and escapes the value", () => {
  assert.equal(attr("title", null), "");
  assert.equal(attr("title", false), "");
  assert.equal(attr("aria-expanded", true), ' aria-expanded="true"');
  assert.equal(attr("title", "a\"b"), ' title="a&quot;b"');
});

test("attr leaves out javascript: links, whatever the case and the spaces", () => {
  assert.equal(attr("href", "javascript:alert(1)"), "");
  assert.equal(attr("src", "  JaVa Script:x"), "");
  assert.equal(attr("href", "\u0001javascript:alert(1)"), "");
  assert.equal(attr("href", "\u0000java\tscript:alert(1)"), "");
  assert.equal(attr("href", "https://loja.test"), ' href="https://loja.test"');
  assert.equal(attr("data-link", "javascript:ok"), ' data-link="javascript:ok"');
});

test("attr leaves out vbscript: and data: on every URL attribute", () => {
  for (const name of ["href", "src", "action", "formaction", "poster", "xlink:href"]) {
    assert.equal(attr(name, "vbscript:x"), "", name);
    assert.equal(attr(name, " JaVa\u0001Script:x"), "", name);
    assert.equal(attr(name, "data:text/html,x"), "", name);
    assert.equal(attr(name, "https://loja.test"), ` ${name}="https://loja.test"`, name);
  }
});

test("attr allows data:image/ only in src", () => {
  assert.equal(attr("src", "data:image/png;base64,AA"), ' src="data:image/png;base64,AA"');
  for (const name of ["href", "action", "formaction", "poster", "xlink:href"]) {
    assert.equal(attr(name, "data:image/png;base64,AA"), "", name);
  }
});

test("boolAttr follows Ruby truthiness: only nil and false leave the name out", () => {
  assert.equal(boolAttr("disabled", true), " disabled");
  assert.equal(boolAttr("disabled", 0), " disabled");
  assert.equal(boolAttr("disabled", null), "");
  assert.equal(boolAttr("disabled", false), "");
});

test("classAttr joins the static classes with the names that are on", () => {
  assert.equal(classAttr("error", [["active", true], ["failed", null]]), ' class="error active"');
  assert.equal(classAttr(null, [["on", false]]), "");
  assert.equal(classAttr("  a   b ", []), ' class="a b"');
});

test("styleAttr adds the declarations after the static style", () => {
  assert.equal(styleAttr("color: red", [["width", "10px"], ["top", null]]), ' style="color: red; width: 10px;"');
  assert.equal(styleAttr(null, [["top", false]]), "");
});

test("localsAttr writes the JSON in a single-quoted attribute, decimals as text", () => {
  assert.equal(localsAttr({}), "");
  assert.equal(localsAttr({ i: 0 }), ` data-locals='{"i":0}'`);
  assert.equal(localsAttr({ p: { name: "<a'b>", price: D.from("12.50") } }),
    ` data-locals='{"p":{"name":"&lt;a&#39;b&gt;","price":"12.5"}}'`);
});
