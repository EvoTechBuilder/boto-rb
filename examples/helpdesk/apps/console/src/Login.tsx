import { useEffect, useState, type FormEvent } from "react";
import { BotoApiError } from "./api/tickets/client";
import type { DemoAccessSchema, SessionSchema } from "./api/tickets/types";
import { ROLE_LABEL } from "./labels";
import { FAILURE_MESSAGE, type Api } from "./session";

interface Props {
  api: Api;
  onLogin: (session: SessionSchema) => void;
}

const LOGIN_MESSAGES: Partial<Record<number, string>> = {
  401: "E-mail ou senha inválidos",
  429: "Muitas tentativas, espere um minuto",
};

function loginMessage(failure: unknown): string {
  const status = failure instanceof BotoApiError ? failure.status : 0;
  return LOGIN_MESSAGES[status] ?? FAILURE_MESSAGE;
}

export function Login({ api, onLogin }: Props) {
  const [email, setEmail] = useState("");
  const [password, setPassword] = useState("");
  const [error, setError] = useState<string | null>(null);
  const [busy, setBusy] = useState(false);
  const [demo, setDemo] = useState<DemoAccessSchema[]>([]);

  useEffect(() => {
    let ignore = false;
    // A 404 means the demo is off; any failure just hides the demo panel.
    api.demoIndex().then(
      (accesses) => {
        if (!ignore) setDemo(accesses);
      },
      () => {},
    );
    return () => {
      ignore = true;
    };
  }, [api]);

  async function submit(event: FormEvent<HTMLFormElement>) {
    event.preventDefault();
    setBusy(true);
    setError(null);
    try {
      onLogin(await api.authLogin({ body: { email, password } }));
    } catch (failure) {
      setError(loginMessage(failure));
    } finally {
      setBusy(false);
    }
  }

  function fillWith(access: DemoAccessSchema) {
    setEmail(access.login);
    setPassword(access.password);
    setError(null);
  }

  return (
    <section className="login">
      <h2>Entrar</h2>
      {error && <p role="alert">{error}</p>}
      <form onSubmit={submit} className="stack">
        <label>
          E-mail
          <input type="email" autoComplete="username" required value={email} onChange={(e) => setEmail(e.target.value)} />
        </label>
        <label>
          Senha
          <input
            type="password"
            autoComplete="current-password"
            required
            value={password}
            onChange={(e) => setPassword(e.target.value)}
          />
        </label>
        <button type="submit" disabled={busy}>
          Entrar
        </button>
      </form>

      {demo.length > 0 && (
        <section className="demo" aria-labelledby="demo-title">
          <h3 id="demo-title">Acesso de demonstração</h3>
          <ul>
            {demo.map((access) => (
              <li key={access.login}>
                <span>{ROLE_LABEL[access.role] ?? access.role}</span> <code>{access.login}</code>{" "}
                <code>{access.password}</code>{" "}
                <button type="button" onClick={() => fillWith(access)}>
                  Usar este acesso
                </button>
              </li>
            ))}
          </ul>
        </section>
      )}
    </section>
  );
}
