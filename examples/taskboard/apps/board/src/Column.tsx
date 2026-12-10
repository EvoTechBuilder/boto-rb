import { Fragment, useRef, useState, type DragEvent, type FormEvent } from "react";
import type { BoardColumnSchema, CardSchema } from "./api/tasks/types";
import { isAt, movesFor, type Columns, type Move, type Target } from "./columns";
import { Card, CARD_DRAG_TYPE } from "./Card";

interface Props {
  column: BoardColumnSchema;
  columns: Columns;
  onMove: (card: CardSchema, move: Move) => void;
  onDrop: (cardId: number, columnId: number, index: number) => void;
  onCreate: (columnId: number, title: string) => Promise<boolean>;
  focusTarget: Target | null;
  onFocused: () => void;
}

export function Column({ column, columns, onMove, onDrop, onCreate, focusTarget, onFocused }: Props) {
  const [title, setTitle] = useState("");
  const [dropIndex, setDropIndex] = useState<number | null>(null);
  const list = useRef<HTMLUListElement>(null);

  async function submit(event: FormEvent<HTMLFormElement>) {
    event.preventDefault();
    const text = title.trim();
    if (text === "") return;
    if (await onCreate(column.id, text)) setTitle("");
  }

  // The card is dropped before the first card whose middle is below the pointer.
  function indexAt(clientY: number): number {
    const cards = Array.from(list.current?.querySelectorAll<HTMLElement>("li.card") ?? []);
    const index = cards.findIndex((card) => {
      const box = card.getBoundingClientRect();
      return clientY < box.top + box.height / 2;
    });
    return index === -1 ? cards.length : index;
  }

  function dragOver(event: DragEvent<HTMLElement>) {
    if (!event.dataTransfer.types.includes(CARD_DRAG_TYPE)) return;
    event.preventDefault();
    event.dataTransfer.dropEffect = "move";
    setDropIndex(indexAt(event.clientY));
  }

  function dragLeave(event: DragEvent<HTMLElement>) {
    if (!event.currentTarget.contains(event.relatedTarget as Node | null)) setDropIndex(null);
  }

  function drop(event: DragEvent<HTMLElement>) {
    const cardId = Number(event.dataTransfer.getData(CARD_DRAG_TYPE));
    event.preventDefault();
    setDropIndex(null);
    if (cardId) onDrop(cardId, column.id, indexAt(event.clientY));
  }

  const marker = <li className="drop-marker" aria-hidden="true" />;

  return (
    <section
      className={dropIndex === null ? "column" : "column drop-target"}
      aria-label={column.name}
      onDragOver={dragOver}
      onDragLeave={dragLeave}
      onDrop={drop}
    >
      <h3>
        {column.name} <span className="count">{column.cards.length}</span>
      </h3>
      <ul className="cards" ref={list}>
        {column.cards.map((card, index) => (
          <Fragment key={card.id}>
            {dropIndex === index && marker}
            <Card
              card={card}
              moves={movesFor(columns, card)}
              onMove={(move) => onMove(card, move)}
              focus={isAt(card, focusTarget)}
              onFocused={onFocused}
            />
          </Fragment>
        ))}
        {dropIndex === column.cards.length && marker}
      </ul>
      <form onSubmit={submit} className="new-card">
        <input
          aria-label={`Novo card em ${column.name}`}
          placeholder="Novo card"
          value={title}
          onChange={(e) => setTitle(e.target.value)}
        />
        <button type="submit">Adicionar</button>
      </form>
    </section>
  );
}
