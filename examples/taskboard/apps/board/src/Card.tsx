import type { CardSchema } from "./api/tasks/types";
import type { CardMoves, Move } from "./columns";

interface Props {
  card: CardSchema;
  moves: CardMoves;
  onMove: (move: Move) => void;
}

interface MoveButtonProps {
  label: string;
  symbol: string;
  move: Move | undefined;
  onMove: (move: Move) => void;
}

function MoveButton({ label, symbol, move, onMove }: MoveButtonProps) {
  return (
    <button type="button" aria-label={label} disabled={!move} onClick={() => move && onMove(move)}>
      {symbol}
    </button>
  );
}

export function Card({ card, moves, onMove }: Props) {
  return (
    <li className="card">
      <p>{card.title}</p>
      <div className="card-actions">
        <MoveButton label={`Mover "${card.title}" para a coluna anterior`} symbol="←" move={moves.previousColumn} onMove={onMove} />
        <MoveButton label={`Subir "${card.title}"`} symbol="↑" move={moves.up} onMove={onMove} />
        <MoveButton label={`Descer "${card.title}"`} symbol="↓" move={moves.down} onMove={onMove} />
        <MoveButton label={`Mover "${card.title}" para a coluna seguinte`} symbol="→" move={moves.nextColumn} onMove={onMove} />
      </div>
    </li>
  );
}
