// Reads the payload of a snapshot token (base64url(JSON).base64url(HMAC)). It never checks the signature:
// the server does, and the browser only needs the states, inputs and the class.

export function readPayload(token) {
  const [head] = token.split(".");
  const base64 = head.replace(/-/g, "+").replace(/_/g, "/");
  const padded = base64.padEnd(Math.ceil(base64.length / 4) * 4, "=");
  const bytes = Uint8Array.from(atob(padded), (char) => char.charCodeAt(0));
  return JSON.parse(new TextDecoder().decode(bytes));
}
