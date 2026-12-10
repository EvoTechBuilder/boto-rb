import type { BoardColumnSchema, BoardStateSchema, CardSchema } from "./api/tasks/types";

export type Columns = BoardColumnSchema[];

export interface Move {
  column_id: number;
  position: number;
}

export interface CardMoves {
  previousColumn?: Move;
  nextColumn?: Move;
  up?: Move;
  down?: Move;
}

function byPosition<T extends { position: number }>(a: T, b: T): number {
  return a.position - b.position;
}

export function fromState(state: BoardStateSchema): Columns {
  return [...state.columns]
    .sort(byPosition)
    .map((column) => ({ ...column, cards: [...column.cards].sort(byPosition) }));
}

function renumber(cards: CardSchema[]): CardSchema[] {
  return cards.map((card, position) => ({ ...card, position }));
}

// Same rule as the server: the card leaves its column and lands at `position` in its target column.
export function placeCard(columns: Columns, card: CardSchema): Columns {
  return columns.map((column) => {
    const others = column.cards.filter((other) => other.id !== card.id);
    if (column.id === card.column_id) others.splice(card.position, 0, card);
    return { ...column, cards: renumber(others) };
  });
}

function columnMove(target: BoardColumnSchema | undefined): Move | undefined {
  return target && { column_id: target.id, position: target.cards.length };
}

function cardMove(column: BoardColumnSchema, position: number): Move | undefined {
  return position >= 0 && position < column.cards.length ? { column_id: column.id, position } : undefined;
}

export function movesFor(columns: Columns, card: CardSchema): CardMoves {
  const columnIndex = columns.findIndex((column) => column.id === card.column_id);
  const column = columns[columnIndex];
  const cardIndex = column.cards.findIndex((other) => other.id === card.id);
  return {
    previousColumn: columnMove(columns[columnIndex - 1]),
    nextColumn: columnMove(columns[columnIndex + 1]),
    up: cardMove(column, cardIndex - 1),
    down: cardMove(column, cardIndex + 1),
  };
}
