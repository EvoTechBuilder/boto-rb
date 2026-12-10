import { useCallback, useMemo, useState } from "react";
import "./App.css";
import { Board } from "./Board";
import { Boards } from "./Boards";
import { Login } from "./Login";
import type { BoardSchema } from "./api/tasks/types";
import { createApi } from "./session";

const SESSION_EXPIRED = "Sua sessão expirou. Entre de novo.";

export function App() {
  const [token, setToken] = useState<string | null>(null);
  const [board, setBoard] = useState<BoardSchema | null>(null);
  const [notice, setNotice] = useState<string | null>(null);
  const api = useMemo(() => createApi(token), [token]);
  const base = import.meta.env.BASE_URL;

  const signOut = useCallback((message: string | null = null) => {
    setToken(null);
    setBoard(null);
    setNotice(message);
  }, []);
  const onSessionExpired = useCallback(() => signOut(SESSION_EXPIRED), [signOut]);

  return (
    <>
      <header className="topbar">
        <picture>
          <source srcSet={`${base}boto-logo-dark.svg`} media="(prefers-color-scheme: dark)" />
          <img src={`${base}boto-logo.svg`} alt="Boto" height={32} />
        </picture>
        <h1>Taskboard</h1>
        {token && (
          <button type="button" onClick={() => signOut()}>
            Sair
          </button>
        )}
      </header>
      <main>
        {notice && <p role="alert" className="notice">{notice}</p>}
        {token === null && (
          <Login
            api={api}
            onLogin={(value) => {
              setToken(value);
              setNotice(null);
            }}
          />
        )}
        {token !== null && board === null && (
          <Boards api={api} onOpen={setBoard} onSessionExpired={onSessionExpired} />
        )}
        {token !== null && board !== null && (
          <Board api={api} board={board} onBack={() => setBoard(null)} onSessionExpired={onSessionExpired} />
        )}
      </main>
    </>
  );
}
