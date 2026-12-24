import { useEffect, useState, type FormEvent } from "react";
import type { TicketStateSchema } from "./api/tickets/types";
import { authorLabel, withMessage, withTicket } from "./conversationState";
import { PRIORITY_LABEL, STATUS_LABEL } from "./labels";
import type { Claims } from "./jwt";
import { FAILURE_MESSAGE, isUnauthorized, type Api } from "./session";
import { useTyping } from "./useTyping";
import { typingLabel } from "./typingState";

interface Props {
  api: Api;
  me: Claims;
  ticketId: number;
  onBack: () => void;
  onSessionExpired: () => void;
}

// The snapshot comes with the state event; a reconnect resumes from Last-Event-ID, so the messages are not repeated.
export function Conversation({ api, me, ticketId, onBack, onSessionExpired }: Props) {
  const [conversation, setConversation] = useState<TicketStateSchema | null>(null);
  const [live, setLive] = useState(false);
  const [error, setError] = useState<string | null>(null);
  const [text, setText] = useState("");
  const [busy, setBusy] = useState(false);
  const typing = useTyping(api, ticketId, me);

  useEffect(() => {
    const subscription = api.ticketsEvents.subscribe(
      { id: ticketId },
      {
        state: (data) => setConversation(data),
        ticket: (ticket) => setConversation((current) => current && withTicket(current, ticket)),
        message: (message) => setConversation((current) => current && withMessage(current, message)),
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
  }, [api, ticketId, onSessionExpired]);

  async function send(event: FormEvent<HTMLFormElement>) {
    event.preventDefault();
    typing.onSubmit();
    setBusy(true);
    setError(null);
    try {
      // The message comes back on the stream, so the list is not changed here.
      await api.messagesCreate({ id: ticketId, body: { text } });
      setText("");
    } catch (failure) {
      if (isUnauthorized(failure)) onSessionExpired();
      else setError(FAILURE_MESSAGE);
    } finally {
      setBusy(false);
    }
  }

  const ticket = conversation?.ticket;
  const typingNotice = ticket ? typingLabel(typing.typers, ticket.customer_id) : null;

  return (
    <section className="conversation">
      <header className="section-head">
        <button type="button" onClick={onBack}>
          Voltar
        </button>
        <h2>{ticket ? ticket.subject : "Chamado"}</h2>
        {ticket && (
          <span className="muted">
            {STATUS_LABEL[ticket.status]} · {PRIORITY_LABEL[ticket.priority]}
          </span>
        )}
        <span role="status" className={live ? "live on" : "live"}>
          {live ? "ao vivo" : "conectando…"}
        </span>
      </header>
      {error && <p role="alert">{error}</p>}
      {conversation === null ? (
        <p>Carregando…</p>
      ) : (
        <>
          <ol className="messages">
            {conversation.messages.map((message) => (
              <li key={message.id} className={message.author_id === me.sub ? "message mine" : "message"}>
                <span className="muted">{authorLabel(message, conversation.ticket, me)}</span>
                <p>{message.text}</p>
              </li>
            ))}
          </ol>
          <p className="typing" role="status" aria-live="polite">
            {typingNotice}
          </p>
          <form onSubmit={send} className="reply">
            <input
              aria-label="Mensagem"
              required
              maxLength={4000}
              value={text}
              onChange={(e) => {
                setText(e.target.value);
                typing.onInput(e.target.value);
              }}
              placeholder="Escreva uma mensagem"
            />
            <button type="submit" disabled={busy}>
              Enviar
            </button>
          </form>
        </>
      )}
    </section>
  );
}
