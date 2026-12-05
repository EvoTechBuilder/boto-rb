import { test } from "node:test";
import assert from "node:assert/strict";
import { readPayload } from "../../../assets/boto-web/net/token.js";

// Same format as Boto::Web::Snapshot::Token: unpadded base64url of the JSON, a dot, then the signature.
const token = (payload) => `${Buffer.from(JSON.stringify(payload)).toString("base64url")}.${Buffer.from("sig").toString("base64url")}`;

test("readPayload returns the payload of a token, without checking the signature", () => {
  const payload = { c: "Cart", i: { id: 3 }, s: { coupon: "BLACK10" }, t: 1765000000 };
  assert.deepEqual(readPayload(token(payload)), payload);
});

test("non-ASCII text in the payload is decoded as UTF-8", () => {
  const payload = { c: "Pedido", s: { name: "Pão de queijo" }, t: 1 };
  assert.deepEqual(readPayload(token(payload)), payload);
});
