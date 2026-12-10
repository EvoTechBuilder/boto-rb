import { test } from "node:test";
import assert from "node:assert/strict";
import { readClaims, renewDelayMs } from "../src/jwt.ts";

// A token with the same shape as the API's: header.payload.signature, the payload in base64url without padding.
const tokenWith = (claims: object) => {
  const payload = Buffer.from(JSON.stringify(claims)).toString("base64url");
  return `eyJhbGciOiJIUzI1NiJ9.${payload}.signature`;
};

test("readClaims reads the subject and the role", () => {
  assert.deepEqual(readClaims(tokenWith({ sub: 7, role: "agent" })), { sub: 7, role: "agent" });
});

test("readClaims rejects a token without the claims the screen needs", () => {
  assert.equal(readClaims(tokenWith({ sub: "7", role: "agent" })), null);
  assert.equal(readClaims(tokenWith({ sub: 7 })), null);
  assert.equal(readClaims("not-a-token"), null);
});

test("renewDelayMs renews a minute before expiry", () => {
  assert.equal(renewDelayMs(900), 840_000);
});

test("renewDelayMs does not renew in a loop for a very short lifetime", () => {
  assert.equal(renewDelayMs(10), 5_000);
});
