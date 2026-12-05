import { test } from "node:test";
import assert from "node:assert/strict";
import { createEventParser } from "../../../assets/boto-web/net/sse.js";

// Same cases as the spa's parser (gems/boto-rb-cli/test/fixtures/type_script/events.test.mjs).
function parse(chunks) {
  const events = [];
  const retries = [];
  const parser = createEventParser(
    (type, data, id) => events.push({ type, data, id }),
    (ms) => retries.push(ms),
  );
  for (const chunk of chunks) parser.push(chunk);
  return { events, retries };
}

test("an event split at every cut point parses the same", () => {
  const text = "event: tick\r\nid: 7\r\ndata: a\r\ndata: b\r\n\r\n";
  const expected = [{ type: "tick", data: "a\nb", id: "7" }];

  for (let cut = 0; cut <= text.length; cut++) {
    assert.deepEqual(parse([text.slice(0, cut), text.slice(cut)]).events, expected, `cut at ${cut}`);
  }
});

test("two events in one chunk are dispatched in order", () => {
  assert.deepEqual(parse(["event: a\ndata: 1\n\ndata: 2\n\n"]).events, [
    { type: "a", data: "1", id: undefined },
    { type: "message", data: "2", id: undefined },
  ]);
});

test("a CRLF split between chunks is one line break", () => {
  assert.deepEqual(parse(["data: a\r", "\n\n"]).events, [{ type: "message", data: "a", id: undefined }]);
});

test("a lone CR ends a line", () => {
  assert.deepEqual(parse(["data: a\r\r"]).events, [{ type: "message", data: "a", id: undefined }]);
});

test("a leading BOM is ignored", () => {
  assert.deepEqual(parse(["﻿data: a\n\n"]).events, [{ type: "message", data: "a", id: undefined }]);
});

test("comment lines are ignored", () => {
  assert.deepEqual(parse([": ping\n\n", "data: a\n\n"]).events, [{ type: "message", data: "a", id: undefined }]);
});

test("an event without data is not dispatched and clears its type", () => {
  assert.deepEqual(parse(["event: x\n\ndata: a\n\n"]).events, [{ type: "message", data: "a", id: undefined }]);
});

test("an id with NUL is ignored", () => {
  assert.deepEqual(parse(["id: 1\0\ndata: a\n\n"]).events, [{ type: "message", data: "a", id: undefined }]);
});

test("retry only takes digits", () => {
  assert.deepEqual(parse(["retry: abc\n\nretry: 5000\n\n"]).retries, [5000]);
});

test("a field without colon has an empty value and one space after the colon is removed", () => {
  assert.deepEqual(parse(["data\n\ndata:  a\n\n"]).events, [
    { type: "message", data: "", id: undefined },
    { type: "message", data: " a", id: undefined },
  ]);
});

test("the last id is kept for the events after it", () => {
  assert.deepEqual(parse(["id: 5\ndata: a\n\ndata: b\n\n"]).events, [
    { type: "message", data: "a", id: "5" },
    { type: "message", data: "b", id: "5" },
  ]);
});
