import type { TicketSchema } from "./api/tickets/types";

// Mirrors the server's queue: the open tickets, earliest deadline first. A ticket that leaves "open" leaves the queue.
export function applyQueueTicket(items: TicketSchema[], ticket: TicketSchema): TicketSchema[] {
  const others = items.filter((item) => item.id !== ticket.id);
  if (ticket.status !== "open") return others;
  return [...others, ticket].sort((a, b) => Date.parse(a.due_at) - Date.parse(b.due_at));
}
