import { useEffect, useState } from "react";
import type { BoardSchema } from "./api/tasks/types";
import { FAILURE_MESSAGE, isUnauthorized, type Api } from "./session";

interface Props {
  api: Api;
  onOpen: (board: BoardSchema) => void;
  onSessionExpired: () => void;
}

export function Boards({ api, onOpen, onSessionExpired }: Props) {
  const [boards, setBoards] = useState<BoardSchema[] | null>(null);
  const [error, setError] = useState<string | null>(null);

  useEffect(() => {
    let ignore = false;
    api.boardsIndex().then(
      (list) => {
        if (!ignore) setBoards(list);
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
      <h2>Quadros</h2>
      {error && <p role="alert">{error}</p>}
      {boards === null && !error && <p>Carregando…</p>}
      {boards?.length === 0 && <p>Nenhum quadro ainda.</p>}
      <ul className="boards">
        {boards?.map((board) => (
          <li key={board.id}>
            <button type="button" onClick={() => onOpen(board)}>
              {board.name}
            </button>
          </li>
        ))}
      </ul>
    </section>
  );
}
