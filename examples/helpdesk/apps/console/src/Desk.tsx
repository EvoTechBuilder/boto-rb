import { useState } from "react";
import { Conversation } from "./Conversation";
import { NewTicket } from "./NewTicket";
import { Queue } from "./Queue";
import type { Claims } from "./jwt";
import type { Api } from "./session";
import { TicketList } from "./TicketList";

interface Props {
  api: Api;
  me: Claims;
  onSessionExpired: () => void;
}

// The agents' desk is the live queue and every ticket; the customer's is their own tickets and a new one.
// Leaving a conversation unmounts the lists, so they load again with the current state.
export function Desk({ api, me, onSessionExpired }: Props) {
  const [openId, setOpenId] = useState<number | null>(null);

  if (openId !== null) {
    return (
      <Conversation
        api={api}
        me={me}
        ticketId={openId}
        onBack={() => setOpenId(null)}
        onSessionExpired={onSessionExpired}
      />
    );
  }

  if (me.role === "agent") {
    return (
      <section className="desk">
        <Queue api={api} onAssigned={setOpenId} onSessionExpired={onSessionExpired} />
        <TicketList api={api} title="Todos os chamados" onOpen={setOpenId} onSessionExpired={onSessionExpired} />
      </section>
    );
  }

  return (
    <section className="desk">
      <NewTicket api={api} onCreated={setOpenId} onSessionExpired={onSessionExpired} />
      <TicketList api={api} title="Meus chamados" onOpen={setOpenId} onSessionExpired={onSessionExpired} />
    </section>
  );
}
