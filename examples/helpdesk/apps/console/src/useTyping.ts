import { useEffect, useRef, useState } from "react";
import type { Claims } from "./jwt";
import type { Api } from "./session";
import { applyTyping, expireTyping, type Typers } from "./typingState";

// The flag is renewed at most this often while the person types, so the other side never sees it run out.
const RENEW_MS = 2000;
// No keystroke for this long means the person stopped.
const IDLE_MS = 3000;
// How often the people who stopped renewing are dropped from the indicator.
const SWEEP_MS = 1000;

type TypingSocket = ReturnType<Api["ticketsTyping"]["connect"]>;

// The typing flags of one ticket over its socket. A failed socket only empties the indicator: the conversation runs on SSE.
export function useTyping(api: Api, ticketId: number, me: Claims) {
  const [typers, setTypers] = useState<Typers>(new Map());
  const socket = useRef<TypingSocket | null>(null);
  const activeSince = useRef<number | null>(null);
  const idle = useRef<ReturnType<typeof setTimeout>>(undefined);

  useEffect(() => {
    const clear = () => {
      activeSince.current = null;
      setTypers(new Map());
    };
    const connection = api.ticketsTyping.connect({ id: ticketId }, {
      typing: (data) => setTypers((current) => applyTyping(current, data, me.sub, Date.now())),
    }, { onReconnect: clear });
    const sweep = setInterval(() => setTypers((current) => expireTyping(current, Date.now())), SWEEP_MS);
    socket.current = connection;
    void connection.done.catch(clear);

    return () => {
      clearInterval(sweep);
      clearTimeout(idle.current);
      connection.stop();
      socket.current = null;
    };
  }, [api, ticketId, me.sub]);

  function stopTyping() {
    clearTimeout(idle.current);
    if (activeSince.current === null) return;
    activeSince.current = null;
    socket.current?.send("typing", { active: false });
  }

  function onInput(value: string) {
    if (value === "") return stopTyping();
    const now = Date.now();
    if (activeSince.current === null || now - activeSince.current >= RENEW_MS) {
      activeSince.current = now;
      socket.current?.send("typing", { active: true });
    }
    clearTimeout(idle.current);
    idle.current = setTimeout(stopTyping, IDLE_MS);
  }

  return { typers, onInput, onSubmit: stopTyping };
}
