import { useEffect, useState, type ReactNode } from "react";
import type { TicketSchema } from "./api/tickets/types";
import { PRIORITY_LABEL, STATUS_LABEL } from "./labels";
import { FAILURE_MESSAGE, isUnauthorized, type Api } from "./session";

interface Props {
  api: Api;
  title: string;
  onOpen: (id: number) => void;
  onSessionExpired: () => void;
}

export function TicketRow({ ticket, children }: { ticket: TicketSchema; children: ReactNode }) {
  return (
    <li className="ticket">
      <span>
        <strong>{ticket.subject}</strong>{" "}
        <span className="muted">
          {STATUS_LABEL[ticket.status]} · {PRIORITY_LABEL[ticket.priority]}
        </span>
      </span>
      {children}
    </li>
  );
}

export function TicketList({ api, title, onOpen, onSessionExpired }: Props) {
  const [tickets, setTickets] = useState<TicketSchema[] | null>(null);
  const [error, setError] = useState<string | null>(null);

  useEffect(() => {
    let ignore = false;
    api.ticketsIndex().then(
      (list) => {
        if (!ignore) setTickets(list);
      },
      (failure: unknown) => {
        if (ignore) return;
        if (isUnauthorized(failure)) onSessionExpired();
        else setError(FAILURE_MESSAGE);
      },
    );
    return () => {
      ignore = true;
    };
  }, [api, onSessionExpired]);

  return (
    <section>
      <h2>{title}</h2>
      {error && <p role="alert">{error}</p>}
      {tickets === null && !error && <p>Carregando…</p>}
      {tickets?.length === 0 && <p>Nenhum chamado ainda.</p>}
      <ul className="tickets">
        {tickets?.map((ticket) => (
          <TicketRow key={ticket.id} ticket={ticket}>
            <button type="button" onClick={() => onOpen(ticket.id)}>
              Abrir
            </button>
          </TicketRow>
        ))}
      </ul>
    </section>
  );
}
