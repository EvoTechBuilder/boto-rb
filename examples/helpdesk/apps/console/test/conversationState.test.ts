import { test } from "node:test";
import assert from "node:assert/strict";
import { authorLabel, withMessage, withTicket } from "../src/conversationState.ts";
import type { MessageSchema, TicketSchema, TicketStateSchema } from "../src/api/tickets/types.ts";

const ticket: TicketSchema = {
  id: 5,
  subject: "Impressora",
  status: "open",
  priority: "high",
  customer_id: 10,
  opened_at: "2026-12-10T10:00:00Z",
  due_at: "2026-12-10T14:00:00Z",
};

const message = (id: number, author_id: number): MessageSchema => ({ id, ticket_id: 5, author_id, text: `msg ${id}` });

const state: TicketStateSchema = { ticket, messages: [message(1, 10)] };

test("withMessage appends a new message", () => {
  const next = withMessage(state, message(2, 20));
  assert.deepEqual(next.messages.map((m) => m.id), [1, 2]);
});

test("withMessage ignores a message the conversation already has", () => {
  assert.equal(withMessage(state, message(1, 10)), state);
});

test("withTicket replaces the ticket and keeps the messages", () => {
  const closed = { ...ticket, status: "closed" as const };
  const next = withTicket(state, closed);
  assert.equal(next.ticket.status, "closed");
  assert.deepEqual(next.messages, state.messages);
});

test("authorLabel tells the customer, the agent and the viewer apart", () => {
  const customer = { sub: 10, role: "customer" };
  const agent = { sub: 20, role: "agent" };
  assert.equal(authorLabel(message(1, 10), ticket, agent), "Cliente");
  assert.equal(authorLabel(message(2, 20), ticket, agent), "Você");
  assert.equal(authorLabel(message(2, 20), ticket, customer), "Atendente");
  assert.equal(authorLabel(message(1, 10), ticket, customer), "Você");
});
