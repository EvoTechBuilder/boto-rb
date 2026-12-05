// Envelopes of PROTOCOL.md. Builds and reads JSON; knows nothing about transports.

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

// `component` is sent only when there is a component (non-empty path).
function envelope(kind, { view, path = [], component, changed = {} }, extra = {}) {
  return {
    v: PROTOCOL_VERSION,
    kind,
    view,
    path,
    ...(path.length > 0 ? { component } : {}),
    changed,
    ...extra,
  };
}

export function actionEnvelope({ action, args = {}, ...rest }) {
  return envelope("action", rest, { action, args });
}

export function refreshEnvelope(params) {
  return envelope("refresh", params);
}

export function blockEnvelope({ block, ...rest }) {
  return envelope("block", rest, { block });
}

export function parseResponse(json) {
  if (json?.v !== PROTOCOL_VERSION) {
    throw new ProtocolError({ status: 400, reason: "unsupported_version" });
  }
  if (json.kind === "error") throw new ProtocolError(json);
  if (json.kind !== "result") throw new ProtocolError({ status: 500, reason: "invalid_response" });
  return json;
}
