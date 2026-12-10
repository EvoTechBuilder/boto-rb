import { useState, type FormEvent } from "react";
import type { CardSchema } from "./api/tasks/types";
import type { Columns } from "./columns";

interface Props {
  columns: Columns;
  onSearch: (text: string) => Promise<CardSchema[] | undefined>;
}

export function Search({ columns, onSearch }: Props) {
  const [text, setText] = useState("");
  const [results, setResults] = useState<CardSchema[] | null>(null);

  async function submit(event: FormEvent<HTMLFormElement>) {
    event.preventDefault();
    const query = text.trim();
    if (query === "") return;
    const found = await onSearch(query);
    if (found) setResults(found);
  }

  function clear() {
    setText("");
    setResults(null);
  }

  const columnName = (id: number) => columns.find((column) => column.id === id)?.name ?? "";

  return (
    <section className="search">
      <form onSubmit={submit} role="search" className="search-form">
        <input
          type="search"
          aria-label="Buscar cards"
          placeholder="Buscar cards"
          value={text}
          onChange={(e) => setText(e.target.value)}
        />
        <button type="submit">Buscar</button>
        <button type="button" onClick={clear}>
          Limpar busca
        </button>
      </form>
      {results &&
        (results.length === 0 ? (
          <p>Nenhum card encontrado.</p>
        ) : (
          <ul>
            {results.map((card) => (
              <li key={card.id}>
                {card.title} <span className="muted">em {columnName(card.column_id)}</span>
              </li>
            ))}
          </ul>
        ))}
    </section>
  );
}
