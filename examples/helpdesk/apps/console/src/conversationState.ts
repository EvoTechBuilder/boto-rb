import type { MessageSchema, TicketSchema, TicketStateSchema } from "./api/tickets/types";
import type { Claims } from "./jwt";

// The stream can repeat a message after a reconnect: a message the conversation already has is ignored.
export function withMessage(state: TicketStateSchema, message: MessageSchema): TicketStateSchema {
  if (state.messages.some((known) => known.id === message.id)) return state;
  return { ...state, messages: [...state.messages, message] };
}

export function withTicket(state: TicketStateSchema, ticket: TicketSchema): TicketStateSchema {
  return { ...state, ticket };
}

export function authorLabel(message: MessageSchema, ticket: TicketSchema, me: Claims): string {
  if (message.author_id === me.sub) return "Você";
  return message.author_id === ticket.customer_id ? "Cliente" : "Atendente";
}
