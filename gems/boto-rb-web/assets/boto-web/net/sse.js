// SSE parser (HTML spec, as the spa's events.ts): text in pieces of any size, events on a blank line.

const LINE_END = /\r\n|\r|\n/;

export function createEventParser(onEvent, onRetry) {
  let partial = "";
  let started = false;
  let skipLineFeed = false;
  let lastId;
  let type = "";
  let data = [];

  function dispatch() {
    if (data.length > 0) onEvent(type || "message", data.join("\n"), lastId);
    type = "";
    data = [];
  }

  function handleLine(line) {
    if (line === "") return dispatch();
    if (line.startsWith(":")) return;
    const colon = line.indexOf(":");
    const name = colon === -1 ? line : line.slice(0, colon);
    const value = colon === -1 ? "" : line.slice(colon + 1).replace(/^ /, "");
    if (name === "event") type = value;
    else if (name === "data") data.push(value);
    else if (name === "id" && !value.includes("\0")) lastId = value;
    else if (name === "retry" && /^[0-9]+$/.test(value)) onRetry(Number(value));
  }

  return {
    push(chunk) {
      if (chunk.length === 0) return;
      let text = chunk;
      if (!started) text = text.replace(/^﻿/, "");
      started = true;
      // A CR at a piece's end may start a CRLF.
      if (skipLineFeed && text.startsWith("\n")) text = text.slice(1);
      skipLineFeed = text.endsWith("\r");
      const lines = (partial + text).split(LINE_END);
      partial = lines.pop();
      lines.forEach(handleLine);
    },
  };
}
