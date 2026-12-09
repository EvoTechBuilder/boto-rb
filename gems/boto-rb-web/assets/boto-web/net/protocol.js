
export const PROTOCOL_VERSION = 1;

export class ProtocolError extends Error {
  constructor({ status, reason, errors = [] }) {
    super(reason);
    this.name = "ProtocolError";
    this.status = status;
    this.reason = reason;
    this.errors = errors;
  }
}

function envelope(kind, { view, path = [], component, changed = {}, browser }, extra = {}) {
  return {
    v: PROTOCOL_VERSION,
    kind,
    view,
    path,
    ...(path.length > 0 ? { component } : {}),
    changed,
    ...(browser && { browser }),
    ...extra,
  };
}

// event: the DOM event, sent only to an action that declares it (the server's View::Event).
export function actionEnvelope({ action, args = {}, event, ...rest }) {
  return envelope("action", rest, { action, args, ...(event && { event }) });
}

// inputs: sent only by a child whose inputs the parent changed (untrusted on the server).
export function refreshEnvelope({ inputs, ...params }) {
  return envelope("refresh", params, inputs === undefined ? {} : { inputs });
}

export function blockEnvelope({ block, ...rest }) {
  return envelope("block", rest, { block });
}

// A child rendered in the browser has no snapshot yet: the mount has no component, the server answers its shell filled in.
export function mountEnvelope({ view, path, inputs, browser }) {
  return { v: PROTOCOL_VERSION, kind: "mount", view, path, changed: {}, inputs, ...(browser && { browser }) };
}

const ANSWERS = ["result", "mounted"];

export function parseResponse(json) {
  if (json?.v !== PROTOCOL_VERSION) {
    throw new ProtocolError({ status: 400, reason: "unsupported_version" });
  }
  if (json.kind === "error") throw new ProtocolError(json);
  if (!ANSWERS.includes(json.kind)) throw new ProtocolError({ status: 500, reason: "invalid_response" });
  return json;
}
