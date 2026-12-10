import { useCallback, useEffect, useState } from "react";
import type { BoardSchema, CardSchema } from "./api/tasks/types";
import { dropMove, findCard, fromState, placeCard, type Columns, type Move, type Target } from "./columns";
import { KEYS_HINT_ID } from "./Card";
import { Column } from "./Column";
import { Search } from "./Search";
import { FAILURE_MESSAGE, isUnauthorized, type Api } from "./session";

interface Props {
  api: Api;
  board: BoardSchema;
  onBack: () => void;
  onSessionExpired: () => void;
}

export function Board({ api, board, onBack, onSessionExpired }: Props) {
  const [columns, setColumns] = useState<Columns | null>(null);
  const [live, setLive] = useState(false);
  const [error, setError] = useState<string | null>(null);
  const [focusTarget, setFocusTarget] = useState<Target | null>(null);
  const clearFocusTarget = useCallback(() => setFocusTarget(null), []);

  // Every change on screen comes from the stream, so each event is applied exactly once.
  useEffect(() => {
    const subscription = api.boardsEvents.subscribe(
      { id: board.id },
      {
        status: (state) => setColumns(fromState(state)),
        card_created: (card) => setColumns((current) => current && placeCard(current, card)),
        card_moved: (card) => setColumns((current) => current && placeCard(current, card)),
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
  }, [api, board.id, onSessionExpired]);

  async function attempt<T>(action: () => Promise<T>): Promise<T | undefined> {
    setError(null);
    try {
      return await action();
    } catch (failure) {
      if (isUnauthorized(failure)) onSessionExpired();
      else setError(FAILURE_MESSAGE);
      return undefined;
    }
  }

  async function createCard(columnId: number, title: string): Promise<boolean> {
    const created = await attempt(() => api.boardsCardsCreate({ id: board.id, body: { column_id: columnId, title } }));
    return created !== undefined;
  }

  function moveCard(card: CardSchema, move: Move) {
    setFocusTarget({ id: card.id, ...move });
    void attempt(() => api.boardsCardsMove({ id: board.id, card_id: card.id, body: move })).then((moved) => {
      if (moved === undefined) clearFocusTarget();
    });
  }

  function dropCard(cardId: number, columnId: number, index: number) {
    const card = columns && findCard(columns, cardId);
    const move = card && dropMove(columns, card, columnId, index);
    if (card && move) moveCard(card, move);
  }

  function search(text: string) {
    return attempt(() => api.boardsCardsSearch({ id: board.id, body: { text } }));
  }

  return (
    <section className="board">
      <header className="board-head">
        <button type="button" onClick={onBack}>
          Voltar aos quadros
        </button>
        <h2>{board.name}</h2>
        <span role="status" className={live ? "live on" : "live"}>
          {live ? "ao vivo" : "conectando…"}
        </span>
      </header>
      {error && <p role="alert">{error}</p>}
      {columns === null ? (
        <p>Carregando…</p>
      ) : (
        <>
          <Search columns={columns} onSearch={search} />
          <p id={KEYS_HINT_ID} className="muted hint">
            Arraste os cards entre as colunas. Pelo teclado, selecione um card e use as setas.
          </p>
          <div className="columns">
            {columns.map((column) => (
              <Column
                key={column.id}
                column={column}
                columns={columns}
                onMove={moveCard}
                onDrop={dropCard}
                onCreate={createCard}
                focusTarget={focusTarget}
                onFocused={clearFocusTarget}
              />
            ))}
          </div>
        </>
      )}
    </section>
  );
}
