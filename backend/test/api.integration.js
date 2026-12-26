import test from 'node:test';
import assert from 'node:assert/strict';
import { randomBytes } from 'node:crypto';
import { SeededRun, findSet } from '../src/game.js';

const base = process.env.TEST_API_URL || 'http://127.0.0.1:8787';
const player = () => randomBytes(24).toString('hex');
async function post(path, body) {
  return fetch(base + path, { method: 'POST', headers: { 'Content-Type': 'application/json' }, body: JSON.stringify(body) });
}
const seedFor = i => 's2-' + i.toString(16).padStart(8, '0');
const score = (id, seed, milliseconds = 50000) => {
  const run = new SeededRun(seed);
  const solutions = [];
  for (let i = 0; i < 5; i++) {
    const solution = findSet(run.board);
    solutions.push(solution);
    run.pick(solution);
  }
  return {player: id, name: 'Test friend', seed, milliseconds, mistakes: 0, solutions};
};

test('scores: more than five, per-player filter, seed filter, immutable/idempotent submissions', async () => {
  const id = player();
  const seed = 's2-' + randomBytes(4).toString('hex');
  const body = score(id, seed, 12345);
  assert.equal((await post('/scores', body)).status, 200);
  assert.equal((await post('/scores', body)).status, 200);
  assert.equal((await post('/scores', {...body, milliseconds: 1234})).status, 409);
  assert.equal((await post('/scores', {...body, player: player(), solutions: []})).status, 400);
  const perSeed = await (await fetch(base + '/scores?seed=' + seed)).json();
  assert.equal(perSeed.scores.length, 1);
  assert.equal(perSeed.scores[0].milliseconds, 12345);
  for (let i = 0; i < 12; i++) assert.equal((await post('/scores', score(id, seedFor(i), 10 + i))).status, 200);
  const all = await (await fetch(base + '/scores?unique=false')).json();
  const unique = await (await fetch(base + '/scores?unique=true')).json();
  assert.ok(all.scores.length >= 13);
  assert.ok(unique.scores.length < all.scores.length);
  assert.equal((await fetch(base + '/scores?seed=nope')).status, 400);
  const legacySeed = seed.replace('s2-', 's1-');
  assert.equal((await post('/scores', score(id, legacySeed, 1))).status, 200);
  const legacy = await (await fetch(base + '/scores?seed=' + legacySeed)).json();
  assert.equal(legacy.scores.length, 1);
  const current = await (await fetch(base + '/scores?unique=false')).json();
  assert.ok(current.scores.every(row => row.seed.startsWith('s2-')));
});

test('timed scores rank by sets, then by the last set, separately per mode', async () => {
  const timed = (id, seed, sets, milliseconds) => {
    const run = new SeededRun(seed);
    const solutions = [];
    for (let i = 0; i < sets; i++) {
      const solution = findSet(run.board);
      solutions.push(solution);
      run.pick(solution);
    }
    return {player: id, name: 'Timed friend', seed, milliseconds, mistakes: 0, solutions};
  };
  const seed = () => '1m-' + randomBytes(4).toString('hex');
  const [a, b, c] = [player(), player(), player()];
  // Far more sets than a person finds, so these rows top the local board.
  assert.equal((await post('/scores', timed(a, seed(), 300, 59000))).status, 200);
  assert.equal((await post('/scores', timed(b, seed(), 301, 59999))).status, 200);
  assert.equal((await post('/scores', timed(c, seed(), 300, 30000))).status, 200);
  assert.equal((await post('/scores', timed(c, seed(), 0, 30000))).status, 400);
  assert.equal((await post('/scores', timed(c, seed(), 3, 60001))).status, 400);
  const top = (await (await fetch(base + '/scores?mode=1m&unique=false')).json()).scores;
  assert.deepEqual(top.slice(0, 3).map(row => [row.sets, row.milliseconds]),
    [[301, 59999], [300, 30000], [300, 59000]]);
  assert.ok(top.every(row => row.seed.startsWith('1m-')));
  const sprint = (await (await fetch(base + '/scores?unique=false')).json()).scores;
  assert.ok(sprint.every(row => row.seed.startsWith('s2-') && row.sets === 5));
  assert.equal((await fetch(base + '/scores?mode=2m')).status, 400);
});

test('daily scores stay on their date leaderboard and cannot replace the first score', async () => {
  const id = player();
  const dayOne = score(id, 'd1-20240229', 4430);
  const dayTwo = score(id, 'd1-20240301', 5100);
  assert.equal((await post('/scores', dayOne)).status, 200);
  assert.equal((await post('/scores', dayOne)).status, 200);
  assert.equal((await post('/scores', {...dayOne, milliseconds: 1})).status, 409);
  assert.equal((await post('/scores', dayTwo)).status, 200);
  assert.equal((await post('/scores', {...dayOne, seed: 'd1-20250229'})).status, 400);
  assert.equal((await post('/scores', score(id, 'd1-99990101'))).status, 400);
  for (const expected of [dayOne, dayTwo]) {
    const result = await (await fetch(base + '/scores?seed=' + expected.seed)).json();
    assert.equal(result.scores.length, 1);
    assert.equal(result.scores[0].seed, expected.seed);
    assert.equal(result.scores[0].milliseconds, expected.milliseconds);
  }
  const sprints = await (await fetch(base + '/scores?mode=s2&unique=false')).json();
  assert.ok(sprints.scores.every(row => row.seed.startsWith('s2-')));
});

test('daily guest scores share an alias across linked devices and take a later nickname', async () => {
  const first = player();
  const second = player();
  const seed = 'd1-20240302';
  const next = 'd1-20240303';
  const read = async day => (await (await fetch(base + '/scores?seed=' + day)).json()).scores;
  await post('/players/device', {player: first, native: 'android'});
  const body = {...score(first, seed, 12345), name: ''};
  const result = await (await post('/scores', body)).json();
  assert.match(result.guestName, /^Guest [A-Z][a-z]+ \d{4}$/);
  assert.deepEqual(await (await post('/scores', body)).json(), result);
  assert.deepEqual(await read(seed), [{
    name: result.guestName, seed, milliseconds: 12345, mistakes: 0, sets: 5, device: null,
  }]);
  assert.equal((await post('/scores', {...score(first, seedFor(0)), name: ''})).status, 400);

  const {code} = await (await post('/players/pairing', {player: first})).json();
  assert.equal((await post('/players/merge', {player: second, target: code})).status, 200);
  const nextBody = {...score(second, next, 20000), name: ''};
  assert.deepEqual(await (await post('/scores', nextBody)).json(), result);
  assert.equal((await read(next))[0].name, result.guestName);

  assert.equal((await post('/players/name', {player: second, name: 'Swift Otter'})).status, 200);
  assert.deepEqual((await read(seed)).map(row => [row.name, row.milliseconds]), [['Swift Otter', 12345]]);
  assert.deepEqual((await read(next)).map(row => [row.name, row.milliseconds]), [['Swift Otter', 20000]]);
});

class Client {
  constructor(room, id, name) {
    this.messages = [];
    this.ws = new WebSocket(base.replace('http', 'ws') + `/rooms/${room}?player=${id}&name=${name}`);
    this.ws.addEventListener('message', event => {
      const data = JSON.parse(event.data);
      this.messages.push(data);
      if (data.type === 'state') this.state = data;
    });
  }
  async wait(predicate) {
    const until = Date.now() + 10000;
    while (Date.now() < until) {
      if (this.state && predicate(this.state)) return this.state;
      await new Promise(resolve => setTimeout(resolve, 20));
    }
    throw new Error('Timed out waiting for race state: ' + JSON.stringify(this.state));
  }
  send(data) { this.ws.send(JSON.stringify(data)); }
  close() { this.ws.close(); }
}

test('same-room rematch requires both players and retains delays with fresh scores and cards', async () => {
  const {room} = await (await post('/rooms', {})).json();
  const first = new Client(room, player(), 'Alice');
  const second = new Client(room, player(), 'Bob');
  try {
    await first.wait(s => s.players.length === 2);
    await second.wait(s => s.players.length === 2);
    first.send({type: 'handicap', milliseconds: 500});
    await first.wait(s => s.players[s.you].handicapMs === 500);
    first.send({type: 'ready'});
    second.send({type: 'ready'});
    await first.wait(s => s.board.length === 12 && s.board.every(c => c !== null));
    first.send({type: 'pick', round: 0, cards: findSet(first.state.board)});
    await first.wait(s => s.players[s.you].progress === 1);
    first.send({type: 'leave'});
    await first.wait(s => s.ended);
    await second.wait(s => s.ended);
    const oldSeed = first.state.seed;
    first.send({type: 'rematch', seed: oldSeed});
    await second.wait(s => s.players[0].rematchReady);
    assert.equal(second.state.ended, true);
    second.send({type: 'rematch', seed: oldSeed});
    await first.wait(s => !s.ended);
    await second.wait(s => !s.ended);
    assert.equal(first.state.seed, null);
    assert.equal(first.state.winner, null);
    assert.deepEqual(first.state.players.map(p => p.progress), [0, 0]);
    assert.deepEqual(first.state.players.map(p => p.mistakes), [0, 0]);
    assert.deepEqual(first.state.players.map(p => p.rematchReady), [false, false]);
    assert.deepEqual(first.state.players.map(p => p.handicapMs), [500, 0]);
    assert.equal(first.state.round, 0);
    assert.deepEqual(first.state.board, []);
    await first.wait(s => s.board.length === 12 && s.board.every(c => c !== null));
    await second.wait(s => s.board.length === 12);
    assert.deepEqual(first.state.board, second.state.board);
    second.send({type: 'leave'});
    await first.wait(s => s.ended);
    assert.notEqual(first.state.seed, oldSeed);
    first.send({type: 'rematch', seed: oldSeed});
    second.send({type: 'rematch', seed: oldSeed});
    await new Promise(resolve => setTimeout(resolve, 100));
    assert.equal(first.state.ended, true);
    assert.deepEqual(first.state.players.map(p => p.rematchReady), [false, false]);
  } finally { first.close(); second.close(); }
});

test('shared game: countdown, shared replacements, validation, reconnect and winner', async () => {
  const {room} = await (await post('/rooms', {})).json();
  const id = player();
  const first = new Client(room, id, 'Alice');
  const second = new Client(room, player(), 'Bob');
  let reconnect;
  try {
    await first.wait(s => s.players.length === 2);
    await second.wait(s => s.players.length === 2);
    assert.deepEqual(first.state.board, []);
    first.send({type: 'ready'});
    second.send({type: 'ready'});
    await first.wait(s => s.startAt !== null);
    assert.deepEqual(first.state.board, []);
    await first.wait(s => s.board.length === 12);
    await second.wait(s => s.board.length === 12);
    assert.deepEqual(first.state.board, second.state.board);
    first.send({type: 'pick', round: 0, cards: [0, 0, 0]});
    await first.wait(s => s.players[s.you].mistakes === 1);
    assert.equal(first.state.players[first.state.you].progress, 0);
    assert.equal(first.state.seed, null); // Seed would reveal withheld cards.
    const starting = [...first.state.board];
    const solution = findSet(starting);
    first.send({type: 'pick', round: 0, cards: solution});
    await first.wait(s => s.players[s.you].progress === 1);
    const nextBoard = [...first.state.board];
    for (let i = 0; i < 12; i++) {
      if (!solution.includes(starting[i])) assert.equal(nextBoard[i], starting[i]);
    }
    await second.wait(s => s.round === 1);
    assert.deepEqual(second.state.board, nextBoard);
    assert.equal(second.state.players[second.state.you].progress, 0);
    first.close();
    await second.wait(s => s.players.some(p => p.name === 'Alice' && !p.connected));
    reconnect = new Client(room, id, 'Alice');
    await reconnect.wait(s => s.players[s.you].progress === 1);
    assert.deepEqual(reconnect.state.board, nextBoard);
    reconnect.send({type: 'pick', round: 0, cards: findSet(reconnect.state.board)});
    await new Promise(resolve => setTimeout(resolve, 100));
    assert.equal(reconnect.state.players[reconnect.state.you].progress, 1);
    for (let round = 1; round < 5; round++) {
      reconnect.send({type: 'pick', round, cards: findSet(reconnect.state.board)});
      await reconnect.wait(s => s.players[s.you].progress === round + 1);
    }
    await second.wait(s => s.ended);
    assert.equal(reconnect.state.winner, reconnect.state.you);
    assert.match(reconnect.state.seed, /^s2-/);
    assert.equal(second.state.winner, reconnect.state.winner);
  } finally { first.close(); second.close(); reconnect?.close(); }
});

test('leaving a started race forfeits it', async () => {
  const {room} = await (await post('/rooms', {})).json();
  const first = new Client(room, player(), 'Alice');
  const second = new Client(room, player(), 'Bob');
  try {
    await first.wait(s => s.players.length === 2);
    await second.wait(s => s.players.length === 2);
    first.send({type: 'ready'});
    second.send({type: 'ready'});
    await first.wait(s => s.startAt !== null);
    first.send({type: 'leave'});
    await second.wait(s => s.ended);
    assert.equal(second.state.winner, second.state.you);
  } finally { first.close(); second.close(); }
});

test('handicap delays validation, survives reconnect, and loses to an earlier opponent claim', async () => {
  const {room} = await (await post('/rooms', {})).json();
  const id = player();
  const first = new Client(room, id, 'Fast');
  const second = new Client(room, player(), 'Friend');
  let reconnect;
  try {
    await first.wait(s => s.players.length === 2);
    await second.wait(s => s.players.length === 2);
    first.send({type: 'handicap', milliseconds: 1200});
    await first.wait(s => s.players[s.you].handicapMs === 1200);
    first.send({type: 'ready'});
    second.send({type: 'ready'});
    await first.wait(s => s.board.length === 12);
    await second.wait(s => s.board.length === 12);
    assert.deepEqual(first.state.board, second.state.board);
    assert.ok(first.state.board.every(c => c !== null));
    const starting = [...first.state.board];
    first.send({type: 'pick', round: 0, cards: findSet(starting)});
    await first.wait(s => s.validationAt !== null);
    const validationAt = first.state.validationAt;
    assert.equal(first.state.players[first.state.you].progress, 0);
    assert.deepEqual(first.state.board, starting);
    first.close();
    reconnect = new Client(room, id, 'Fast');
    await reconnect.wait(s => s.validationAt === validationAt);
    await reconnect.wait(s => s.players[s.you].progress === 1);
    assert.ok(Date.now() >= validationAt);
    assert.equal(reconnect.state.validationAt, null);
    assert.ok(reconnect.state.board.every(c => c !== null));
    await second.wait(s => s.round === 1);
    reconnect.send({type: 'pick', round: 1, cards: findSet(reconnect.state.board)});
    await reconnect.wait(s => s.validationAt !== null);
    second.send({type: 'pick', round: 1, cards: findSet(second.state.board)});
    await reconnect.wait(s => s.round === 2);
    assert.equal(reconnect.state.validationAt, null);
    await new Promise(resolve => setTimeout(resolve, 1300));
    assert.equal(reconnect.state.players[reconnect.state.you].progress, 1);
    assert.equal(reconnect.state.players[1 - reconnect.state.you].progress, 1);
    reconnect.send({type: 'pick', round: 2, cards: [0, 0, 0]});
    await reconnect.wait(s => s.validationAt !== null);
    assert.equal(reconnect.state.players[reconnect.state.you].mistakes, 0);
    await reconnect.wait(s => s.players[s.you].mistakes === 1);
    assert.equal(reconnect.state.validationAt, null);
  } finally { first.close(); second.close(); reconnect?.close(); }
});

test('offline board history accepts idempotent batches independently of scores and nickname', async () => {
  const run = new SeededRun('s2-1234abcd');
  const body = {player: player(), attempts: [{id: '0', board: {
    cards: run.board, anchors: [], differences: null, milliseconds: 120000,
    mistakes: 0, assisted: false, outcome: 'interrupted', source: 's2',
    seed: 's2-1234abcd', recordedAt: Date.now(), solutionCards: [],
  }}]};
  assert.equal((await post('/attempts', body)).status, 200);
  assert.equal((await post('/attempts', body)).status, 200);
  body.attempts[0].id = '1';
  body.attempts[0].board.outcome = 'solved';
  body.attempts[0].board.solutionCards = findSet(run.board);
  assert.equal((await post('/attempts', body)).status, 200);
  body.attempts[0].board.cards = [99];
  assert.equal((await post('/attempts', body)).status, 400);
});


test('shared claims use a global round, award one player, and continue beyond five rounds', async () => {
  const {room} = await (await post('/rooms', {})).json();
  const first = new Client(room, player(), 'Alice');
  const second = new Client(room, player(), 'Bob');
  try {
    await first.wait(s => s.players.length === 2);
    await second.wait(s => s.players.length === 2);
    assert.equal(first.state.mode, 'shared');
    first.send({type: 'ready'});
    second.send({type: 'ready'});
    await first.wait(s => s.board.length === 12);
    await second.wait(s => s.board.length === 12);
    for (let round = 0; round < 9; round++) {
      const winner = round % 2 === 0 ? second : first;
      const loser = winner === first ? second : first;
      const before = [...winner.state.board];
      const solution = findSet(before);
      const loserProgress = loser.state.players[loser.state.you].progress;
      winner.send({type: 'pick', round, cards: solution});
      await winner.wait(s => s.round === round + 1);
      await loser.wait(s => s.round === round + 1);
      const progress = winner.state.players[winner.state.you].progress;
      // Even a valid set from the new board cannot be claimed with the old round.
      loser.send({type: 'pick', round, cards: findSet(loser.state.board) ?? solution});
      await new Promise(resolve => setTimeout(resolve, 60));
      assert.equal(loser.state.players[loser.state.you].progress, loserProgress);
      assert.equal(winner.state.players[winner.state.you].progress, progress);
      assert.deepEqual(first.state.board, second.state.board);
      if (round < 8) {
        assert.equal(winner.state.ended, false);
        assert.ok(findSet(winner.state.board));
        for (let i = 0; i < 12; i++) {
          if (!solution.includes(before[i])) assert.equal(winner.state.board[i], before[i]);
        }
      }
    }
    assert.equal(first.state.ended, true);
    assert.deepEqual(first.state.players.map(p => p.progress), [4, 5]);
    assert.equal(second.state.winner, second.state.you);
  } finally { first.close(); second.close(); }
});


test('simultaneous valid claims award exactly one point and one replacement', async () => {
  const {room} = await (await post('/rooms', {})).json();
  const first = new Client(room, player(), 'Alice');
  const second = new Client(room, player(), 'Bob');
  try {
    await first.wait(s => s.players.length === 2);
    await second.wait(s => s.players.length === 2);
    first.send({type: 'ready'});
    second.send({type: 'ready'});
    await first.wait(s => s.board.length === 12);
    await second.wait(s => s.board.length === 12);
    const before = [...first.state.board];
    const cards = findSet(before);
    first.send({type: 'pick', round: 0, cards});
    second.send({type: 'pick', round: 0, cards});
    await first.wait(s => s.round === 1);
    await second.wait(s => s.round === 1);
    await new Promise(resolve => setTimeout(resolve, 100));
    assert.equal(first.state.players.reduce((sum, p) => sum + p.progress, 0), 1);
    assert.equal(first.state.players.reduce((sum, p) => sum + p.mistakes, 0), 0);
    assert.deepEqual(first.state.board, second.state.board);
    assert.equal(first.state.board.filter((card, i) => card !== before[i]).length, 3);
  } finally { first.close(); second.close(); }
});
