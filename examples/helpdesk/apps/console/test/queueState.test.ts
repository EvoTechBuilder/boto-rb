import { test } from "node:test";
import assert from "node:assert/strict";
import { applyQueueTicket } from "../src/queueState.ts";
import type { TicketSchema } from "../src/api/tickets/types.ts";

const ticket = (id: number, status: TicketSchema["status"], due_at: string): TicketSchema => ({
  id,
  subject: `ticket ${id}`,
  status,
  priority: "normal",
  customer_id: 1,
  opened_at: "2026-12-10T10:00:00Z",
  due_at,
});

const ids = (items: TicketSchema[]) => items.map((item) => item.id);

test("a new open ticket joins the queue by its deadline", () => {
  const items = [ticket(1, "open", "2026-12-10T12:00:00Z"), ticket(2, "open", "2026-12-10T18:00:00Z")];
  const next = applyQueueTicket(items, ticket(3, "open", "2026-12-10T15:00:00Z"));
  assert.deepEqual(ids(next), [1, 3, 2]);
});

test("a ticket that is no longer open leaves the queue", () => {
  const items = [ticket(1, "open", "2026-12-10T12:00:00Z"), ticket(2, "open", "2026-12-10T18:00:00Z")];
  assert.deepEqual(ids(applyQueueTicket(items, ticket(1, "in_progress", "2026-12-10T12:00:00Z"))), [2]);
});

test("an open ticket that changes is replaced, not repeated", () => {
  const items = [ticket(1, "open", "2026-12-10T12:00:00Z")];
  const next = applyQueueTicket(items, { ...items[0], subject: "novo assunto" });
  assert.equal(next.length, 1);
  assert.equal(next[0].subject, "novo assunto");
});
