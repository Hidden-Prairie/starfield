import { SenderError, type Infer, schema, table, t } from 'spacetimedb/server';

const width = 12;
const height = 8;
const pointsToWin = 5;
const starts = [{ x: 0, y: 0 }, { x: 2, y: 0 }, { x: 0, y: 7 }, { x: 11, y: 7 }];
const firstStar = { x: 1, y: 0 };

const Direction = t.enum('Direction', { up: t.unit(), left: t.unit(), down: t.unit(), right: t.unit() });
const game = schema({
  arena: table({ public: true }, {
    id: t.u8().primaryKey(),
    round: t.u32(),
    starX: t.u8(),
    starY: t.u8(),
    winner: t.u8().optional(),
  }),
  player: table({ public: true }, {
    identity: t.identity().primaryKey(),
    seat: t.u8(),
    x: t.u8(),
    y: t.u8(),
    score: t.u8(),
  }),
});
export default game;

type Cell = { x: number; y: number };

function sameCell(a: Cell, b: Cell) {
  return a.x === b.x && a.y === b.y;
}

function freeCell(start: number, occupied: Cell[]): Cell {
  // Scan cyclically in row order, so a given board always picks the same cell.
  for (let offset = 0; offset < width * height; offset++) {
    const index = (start + offset) % (width * height);
    const cell = { x: index % width, y: Math.floor(index / width) };
    if (!occupied.some(ship => sameCell(ship, cell))) return cell;
  }
  throw new SenderError('The arena is full');
}

function roundStart(round: number) {
  return { id: 1, round, starX: firstStar.x, starY: firstStar.y, winner: undefined };
}

export const init = game.init(({ db }) => { db.arena.insert(roundStart(1)); });

export const joinRound = game.reducer(({ db, sender }) => {
  if (db.player.identity.find(sender)) return; // An existing identity keeps its seat.
  const arena = db.arena.id.find(1)!;
  const ships = [...db.player.iter()];
  const seat = starts.findIndex((_, i) => !ships.some(ship => ship.seat === i));
  if (seat === -1) throw new SenderError('All four seats are taken');
  const start = starts[seat];
  const position = freeCell(start.y * width + start.x, [...ships, { x: arena.starX, y: arena.starY }]);
  db.player.insert({ identity: sender, seat, ...position, score: 0 });
});

const steps: Record<Infer<typeof Direction>['tag'], Cell> = {
  up: { x: 0, y: -1 },
  left: { x: -1, y: 0 },
  down: { x: 0, y: 1 },
  right: { x: 1, y: 0 },
};

export const move = game.reducer({ direction: Direction }, ({ db, sender }, { direction }) => {
  const arena = db.arena.id.find(1)!;
  const ship = db.player.identity.find(sender);
  if (!ship || arena.winner !== undefined) throw new SenderError('No active round for this player');

  const step = steps[direction.tag];
  const target = { x: ship.x + step.x, y: ship.y + step.y };
  if (target.x < 0 || target.x >= width || target.y < 0 || target.y >= height) {
    throw new SenderError('That move leaves the arena');
  }
  const ships = [...db.player.iter()];
  if (ships.some(other => sameCell(other, target))) throw new SenderError('That cell is occupied');

  if (target.x !== arena.starX || target.y !== arena.starY) {
    db.player.identity.update({ ...ship, ...target });
    return;
  }

  const score = ship.score + 1;
  db.player.identity.update({ ...ship, ...target, score });
  if (score === pointsToWin) {
    db.arena.id.update({ ...arena, winner: ship.seat });
  } else {
    // The opening race always leads to (0,1), regardless of which ship wins.
    const start = sameCell(target, firstStar) ? width : target.y * width + target.x + 1;
    const star = freeCell(start, [...db.player.iter()]);
    db.arena.id.update({ ...arena, starX: star.x, starY: star.y });
  }
});

export const nextRound = game.reducer(({ db, sender }) => {
  const arena = db.arena.id.find(1)!;
  if (!db.player.identity.find(sender) || arena.winner === undefined) {
    throw new SenderError('A seated player can start the next round after a win');
  }
  for (const ship of [...db.player.iter()]) {
    db.player.identity.update({ ...ship, ...starts[ship.seat], score: 0 });
  }
  db.arena.id.update(roundStart(arena.round + 1));
});
