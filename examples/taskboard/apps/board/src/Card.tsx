import { useEffect, useRef, useState, type DragEvent, type KeyboardEvent } from "react";
import type { CardSchema } from "./api/tasks/types";
import type { CardMoves, Move } from "./columns";

export const CARD_DRAG_TYPE = "application/x-taskboard-card";
export const KEYS_HINT_ID = "card-keys-hint";

interface Props {
  card: CardSchema;
  moves: CardMoves;
  onMove: (move: Move) => void;
  // True once the card stands where it was moved to: it takes the focus back, so the arrows keep moving it.
  focus: boolean;
  onFocused: () => void;
}

// The keyboard alternative to dragging: arrows move the focused card.
const KEY_MOVES: Record<string, keyof CardMoves> = {
  ArrowLeft: "previousColumn",
  ArrowRight: "nextColumn",
  ArrowUp: "up",
  ArrowDown: "down",
};

export function Card({ card, moves, onMove, focus, onFocused }: Props) {
  const [dragging, setDragging] = useState(false);
  const item = useRef<HTMLLIElement>(null);

  useEffect(() => {
    if (!focus) return;
    item.current?.focus();
    onFocused();
  }, [focus, onFocused]);

  function startDrag(event: DragEvent<HTMLLIElement>) {
    event.dataTransfer.setData(CARD_DRAG_TYPE, String(card.id));
    event.dataTransfer.effectAllowed = "move";
    setDragging(true);
  }

  function moveWithKey(event: KeyboardEvent<HTMLLIElement>) {
    const move = moves[KEY_MOVES[event.key]];
    if (!move) return;
    event.preventDefault();
    onMove(move);
  }

  return (
    <li
      ref={item}
      className={dragging ? "card dragging" : "card"}
      draggable
      tabIndex={0}
      aria-describedby={KEYS_HINT_ID}
      onDragStart={startDrag}
      onDragEnd={() => setDragging(false)}
      onKeyDown={moveWithKey}
    >
      {card.title}
    </li>
  );
}
