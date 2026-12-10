import { useCallback, useEffect, useMemo, useRef, useState } from "react";
import "./App.css";
import { Desk } from "./Desk";
import { Login } from "./Login";
import type { SessionSchema } from "./api/tickets/types";
import { readClaims, renewDelayMs } from "./jwt";
import { createApi } from "./session";

const SESSION_EXPIRED = "Sua sessão expirou. Entre de novo.";

export function App() {
  const [session, setSession] = useState<SessionSchema | null>(null);
  const [booting, setBooting] = useState(true);
  const [notice, setNotice] = useState<string | null>(null);
  const started = useRef(false);
  const api = useMemo(() => createApi(session?.token ?? null), [session]);
  const claims = session ? readClaims(session.token) : null;
  const base = import.meta.env.BASE_URL;

  // The refresh cookie rotates on each use: a second call with the old cookie would revoke the family.
  const renew = useCallback(() => createApi(null).authRefresh(), []);

  const signOut = useCallback((message: string | null = null) => {
    setSession(null);
    setNotice(message);
  }, []);
  const onSessionExpired = useCallback(() => signOut(SESSION_EXPIRED), [signOut]);

  // StrictMode runs effects twice in development: the first load asks for the session only once.
  useEffect(() => {
    if (started.current) return;
    started.current = true;
    renew()
      .then(setSession, () => {})
      .finally(() => setBooting(false));
  }, [renew]);

  const expiresIn = session?.expires_in;
  useEffect(() => {
    if (expiresIn === undefined) return;
    const timer = setTimeout(() => renew().then(setSession, () => signOut(SESSION_EXPIRED)), renewDelayMs(expiresIn));
    return () => clearTimeout(timer);
  }, [session, expiresIn, renew, signOut]);

  // The server ends the session at once; the local one ends even if that call fails.
  function logout() {
    void api.authLogout().catch(() => {});
    signOut();
  }

  return (
    <>
      <header className="topbar">
        <picture>
          <source srcSet={`${base}boto-logo-dark.svg`} media="(prefers-color-scheme: dark)" />
          <img src={`${base}boto-logo.svg`} alt="Boto" height={32} />
        </picture>
        <h1>Helpdesk</h1>
        {session && (
          <button type="button" onClick={logout}>
            Sair
          </button>
        )}
      </header>
      <main>
        {notice && <p role="alert" className="notice">{notice}</p>}
        {booting && <p>Carregando…</p>}
        {!booting && session === null && (
          <Login
            api={api}
            onLogin={(value) => {
              setSession(value);
              setNotice(null);
            }}
          />
        )}
        {!booting && session !== null && claims && (
          <Desk api={api} me={claims} onSessionExpired={onSessionExpired} />
        )}
      </main>
    </>
  );
}
