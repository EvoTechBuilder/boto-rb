import { useEffect, useState } from "react";
import type { TicketSchema } from "./api/tickets/types";
import { applyQueueTicket } from "./queueState";
import { FAILURE_MESSAGE, isUnauthorized, type Api } from "./session";
import { TicketRow } from "./TicketList";

interface Props {
  api: Api;
  onAssigned: (id: number) => void;
  onSessionExpired: () => void;
}

// Every change on screen comes from the stream: the snapshot first, then each ticket that changes.
export function Queue({ api, onAssigned, onSessionExpired }: Props) {
  const [items, setItems] = useState<TicketSchema[] | null>(null);
  const [live, setLive] = useState(false);
  const [error, setError] = useState<string | null>(null);

  useEffect(() => {
    const subscription = api.queueEvents.subscribe(
      {
        state: (data) => setItems(data.items),
        ticket: (ticket) => setItems((current) => current && applyQueueTicket(current, ticket)),
      },
      { onOpen: () => setLive(true), onReconnect: () => setLive(false) },
    );
    subscription.done.then(
      () => setLive(false),
      (failure: unknown) => {
        setLive(false);
        if (isUnauthorized(failure)) onSessionExpired();
        else setError(FAILURE_MESSAGE);
      },
    );
    return () => subscription.stop();
  }, [api, onSessionExpired]);

  async function assign(id: number) {
    setError(null);
    try {
      await api.ticketsAssign({ id });
      onAssigned(id);
    } catch (failure) {
      if (isUnauthorized(failure)) onSessionExpired();
      else setError(FAILURE_MESSAGE);
    }
  }

  return (
    <section>
      <header className="section-head">
        <h2>Fila de atendimento</h2>
        <span role="status" className={live ? "live on" : "live"}>
          {live ? "ao vivo" : "conectando…"}
        </span>
      </header>
      {error && <p role="alert">{error}</p>}
      {items === null && !error && <p>Carregando…</p>}
      {items?.length === 0 && <p>Nenhum chamado na fila.</p>}
      <ul className="tickets">
        {items?.map((ticket) => (
          <TicketRow key={ticket.id} ticket={ticket}>
            <button type="button" onClick={() => assign(ticket.id)}>
              Assumir
            </button>
          </TicketRow>
        ))}
      </ul>
    </section>
  );
}
