import { test } from "node:test";
import assert from "node:assert/strict";
import { TYPING_TTL_MS, applyTyping, expireTyping, typingLabel, type Typers } from "../src/typingState.ts";

const CUSTOMER = 10;
const AGENT = 20;
const VIEWER = 30;
const NOW = 1_000_000;
const flag = (user_id: number, active: boolean) => ({ user_id, active });

test("applyTyping starts the flag of another user until its time runs out", () => {
  const next = applyTyping(new Map(), flag(CUSTOMER, true), VIEWER, NOW);
  assert.equal(next.get(CUSTOMER), NOW + TYPING_TTL_MS);
});

test("applyTyping ignores the viewer's own flag", () => {
  const typers: Typers = new Map();
  assert.equal(applyTyping(typers, flag(VIEWER, true), VIEWER, NOW), typers);
});

test("applyTyping clears the flag of a user who stopped", () => {
  const typers = applyTyping(new Map(), flag(AGENT, true), VIEWER, NOW);
  assert.equal(applyTyping(typers, flag(AGENT, false), VIEWER, NOW + 1).has(AGENT), false);
});

test("expireTyping drops who did not renew, and keeps the same map when nobody expired", () => {
  const typers = new Map([[CUSTOMER, NOW + 100], [AGENT, NOW + 5000]]);
  const later = expireTyping(typers, NOW + 1000);
  assert.deepEqual([...later.keys()], [AGENT]);
  assert.equal(expireTyping(later, NOW + 1000), later);
});

test("typingLabel names the customer when the customer types, the agents otherwise", () => {
  assert.equal(typingLabel(new Map(), CUSTOMER), null);
  assert.equal(typingLabel(new Map([[CUSTOMER, NOW]]), CUSTOMER), "Cliente está digitando…");
  assert.equal(typingLabel(new Map([[AGENT, NOW]]), CUSTOMER), "Atendente está digitando…");
});
