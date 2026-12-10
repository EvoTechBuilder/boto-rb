import { test } from "node:test";
import assert from "node:assert/strict";
import { fromState, movesFor, placeCard, type Columns } from "../src/columns.ts";
import type { CardSchema } from "../src/api/tasks/types.ts";

const card = (id: number, column_id: number, position: number): CardSchema => ({
  id,
  column_id,
  title: `card ${id}`,
  position,
});

function board(): Columns {
  return [
    { id: 1, name: "Todo", position: 0, cards: [card(1, 1, 0), card(2, 1, 1), card(3, 1, 2)] },
    { id: 2, name: "Doing", position: 1, cards: [card(4, 2, 0)] },
    { id: 3, name: "Done", position: 2, cards: [] },
  ];
}

const ids = (columns: Columns) => columns.map((column) => column.cards.map((c) => c.id));
const positions = (columns: Columns) => columns.map((column) => column.cards.map((c) => c.position));

test("fromState sorts columns and cards by position", () => {
  const columns = fromState({
    columns: [
      { id: 2, name: "B", position: 1, cards: [card(9, 2, 1), card(8, 2, 0)] },
      { id: 1, name: "A", position: 0, cards: [] },
    ],
  });
  assert.deepEqual(
    columns.map((c) => c.id),
    [1, 2],
  );
  assert.deepEqual(
    columns[1].cards.map((c) => c.id),
    [8, 9],
  );
});

test("placeCard moves a card to another column and renumbers both", () => {
  const moved = { ...card(2, 2, 0) };
  const result = placeCard(board(), moved);
  assert.deepEqual(ids(result), [[1, 3], [2, 4], []]);
  assert.deepEqual(positions(result), [[0, 1], [0, 1], []]);
});

test("placeCard reorders inside the same column", () => {
  const result = placeCard(board(), card(1, 1, 2));
  assert.deepEqual(ids(result), [[2, 3, 1], [4], []]);
  assert.deepEqual(positions(result), [[0, 1, 2], [0], []]);
});

test("placeCard appends when the position is past the end", () => {
  const result = placeCard(board(), card(1, 1, 99));
  assert.deepEqual(ids(result), [[2, 3, 1], [4], []]);
});

test("placeCard adds a new card at the end of its column", () => {
  const result = placeCard(board(), card(5, 3, 0));
  assert.deepEqual(ids(result), [[1, 2, 3], [4], [5]]);
});

test("movesFor gives no previous or up move at the edges", () => {
  const moves = movesFor(board(), card(1, 1, 0));
  assert.equal(moves.previousColumn, undefined);
  assert.equal(moves.up, undefined);
  assert.deepEqual(moves.nextColumn, { column_id: 2, position: 1 });
  assert.deepEqual(moves.down, { column_id: 1, position: 1 });
});

test("movesFor targets the end of the neighbour column and the last card slot", () => {
  const moves = movesFor(board(), card(3, 1, 2));
  assert.equal(moves.down, undefined);
  assert.deepEqual(moves.up, { column_id: 1, position: 1 });
  assert.deepEqual(moves.previousColumn, undefined);
  assert.deepEqual(moves.nextColumn, { column_id: 2, position: 1 });
});

test("movesFor offers both neighbour columns in the middle", () => {
  const moves = movesFor(board(), card(4, 2, 0));
  assert.deepEqual(moves.previousColumn, { column_id: 1, position: 3 });
  assert.deepEqual(moves.nextColumn, { column_id: 3, position: 0 });
});

test("movesFor has no next column for the last column", () => {
  const columns = placeCard(board(), card(5, 3, 0));
  const moves = movesFor(columns, card(5, 3, 0));
  assert.equal(moves.nextColumn, undefined);
  assert.deepEqual(moves.previousColumn, { column_id: 2, position: 1 });
});
