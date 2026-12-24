import type { TypingSchema } from "./api/tickets/types";

// A flag lasts this long unless its owner renews it: the hook sends one every 2 s while the person types.
export const TYPING_TTL_MS = 5000;

// user id -> the time (ms) when that user's flag runs out.
export type Typers = ReadonlyMap<number, number>;

// An active flag starts or renews the user's time, an inactive one clears it. The viewer's own flag never shows.
export function applyTyping(typers: Typers, event: TypingSchema, viewerId: number, now: number): Typers {
  if (event.user_id === viewerId) return typers;
  const next = new Map(typers);
  if (event.active) next.set(event.user_id, now + TYPING_TTL_MS);
  else next.delete(event.user_id);
  return next;
}

// Returns the same map when nobody ran out, so React skips the render.
export function expireTyping(typers: Typers, now: number): Typers {
  const live = [...typers].filter(([, until]) => until > now);
  return live.length === typers.size ? typers : new Map(live);
}

export function typingLabel(typers: Typers, customerId: number): string | null {
  if (typers.size === 0) return null;
  return typers.has(customerId) ? "Cliente está digitando…" : "Atendente está digitando…";
}
