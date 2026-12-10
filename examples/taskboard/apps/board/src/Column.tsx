import { useState, type FormEvent } from "react";
import type { BoardColumnSchema, CardSchema } from "./api/tasks/types";
import { movesFor, type Columns, type Move } from "./columns";
import { Card } from "./Card";

interface Props {
  column: BoardColumnSchema;
  columns: Columns;
  onMove: (card: CardSchema, move: Move) => void;
  onCreate: (columnId: number, title: string) => Promise<boolean>;
}

export function Column({ column, columns, onMove, onCreate }: Props) {
  const [title, setTitle] = useState("");

  async function submit(event: FormEvent<HTMLFormElement>) {
    event.preventDefault();
    const text = title.trim();
    if (text === "") return;
    if (await onCreate(column.id, text)) setTitle("");
  }

  return (
    <section className="column" aria-label={column.name}>
      <h3>
        {column.name} <span className="count">{column.cards.length}</span>
      </h3>
      <ul className="cards">
        {column.cards.map((card) => (
          <Card key={card.id} card={card} moves={movesFor(columns, card)} onMove={(move) => onMove(card, move)} />
        ))}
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
