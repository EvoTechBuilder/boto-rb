import { useState, type FormEvent } from "react";
import type { TicketInputSchema } from "./api/tickets/types";
import { PRIORITY_LABEL } from "./labels";
import { FAILURE_MESSAGE, isUnauthorized, type Api } from "./session";

interface Props {
  api: Api;
  onCreated: (id: number) => void;
  onSessionExpired: () => void;
}

const PRIORITIES = Object.keys(PRIORITY_LABEL) as TicketInputSchema["priority"][];

export function NewTicket({ api, onCreated, onSessionExpired }: Props) {
  const [subject, setSubject] = useState("");
  const [priority, setPriority] = useState<TicketInputSchema["priority"]>("normal");
  const [text, setText] = useState("");
  const [error, setError] = useState<string | null>(null);
  const [busy, setBusy] = useState(false);

  async function submit(event: FormEvent<HTMLFormElement>) {
    event.preventDefault();
    setBusy(true);
    setError(null);
    try {
      const ticket = await api.ticketsCreate({ body: { subject, priority, text } });
      onCreated(ticket.id);
    } catch (failure) {
      if (isUnauthorized(failure)) onSessionExpired();
      else setError(FAILURE_MESSAGE);
    } finally {
      setBusy(false);
    }
  }

  return (
    <section>
      <h2>Novo chamado</h2>
      {error && <p role="alert">{error}</p>}
      <form onSubmit={submit} className="stack">
        <label>
          Assunto
          <input required maxLength={200} value={subject} onChange={(e) => setSubject(e.target.value)} />
        </label>
        <label>
          Prioridade
          <select value={priority} onChange={(e) => setPriority(e.target.value as TicketInputSchema["priority"])}>
            {PRIORITIES.map((value) => (
              <option key={value} value={value}>
                {PRIORITY_LABEL[value]}
              </option>
            ))}
          </select>
        </label>
        <label>
          Mensagem
          <textarea required maxLength={4000} rows={4} value={text} onChange={(e) => setText(e.target.value)} />
        </label>
        <button type="submit" disabled={busy}>
          Abrir chamado
        </button>
      </form>
    </section>
  );
}
