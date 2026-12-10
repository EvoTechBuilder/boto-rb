import { BotoApiError, createClient, type HeaderMap } from "./api/tickets/client";
import { EventStreamError } from "./api/boto/events";

export type Api = ReturnType<typeof createClient>;

export const FAILURE_MESSAGE = "Não foi possível concluir. Tente de novo.";

// The access token lives only in the caller's memory: it is passed in, never stored.
export function createApi(token: string | null): Api {
  const headers = (): HeaderMap => (token ? { Authorization: `Bearer ${token}` } : {});
  return createClient({ headers });
}

export function isUnauthorized(error: unknown): boolean {
  return (error instanceof BotoApiError || error instanceof EventStreamError) && error.status === 401;
}
