// Copyright (C) 2026 Florian Loitsch.
import test from 'node:test';
import assert from 'node:assert/strict';
import {randomBytes} from 'node:crypto';
import {SeededRun, findSet} from '../src/game.js';

const base = process.env.TEST_API_URL || 'http://127.0.0.1:8787';
const adminToken = process.env.TEST_MERGE_ADMIN_TOKEN;
const id = () => randomBytes(24).toString('hex');
const name = () => 'Player ' + randomBytes(5).toString('hex');

async function post(path, body, status = 200, headers = {}) {
  const response = await fetch(base + path, {
    method: 'POST', body: JSON.stringify(body),
    headers: {'Content-Type': 'application/json', ...headers},
  });
  const result = await response.json();
  assert.equal(response.status, status, JSON.stringify(result));
  return result;
}

const profile = (player, native) => post('/players/profile', {player, native});
const requests = player => post('/players/merge-requests', {player});
const submit = (player, target) => post('/players/merge-requests', {
  player, target, note: 'My old desktop browser.',
});
const auth = () => ({Authorization: 'Bearer ' + adminToken});
const review = (id, state, status = 200, headers = auth()) =>
  post('/players/merge-admin/api', {id, state}, status, headers);

async function pending() {
  const response = await fetch(base + '/players/merge-admin/api', {headers: auth()});
  assert.equal(response.status, 200);
  return (await response.json()).requests;
}

function run(seed) {
  const game = new SeededRun(seed);
  const solutions = [];
  for (let i = 0; i < 5; i++) {
    const found = findSet(game.board);
    solutions.push(found);
    game.pick(found);
  }
  return solutions;
}

test('profiles distinguish duplicate names and expose only a linked player’s accepted scores and stats', async () => {
  const [a, b, outsider] = [id(), id(), id()];
  const nick = name();
  const seed = 's2-' + randomBytes(4).toString('hex');
  const solutions = run(seed);
  await post('/players/name', {player: a, name: nick});
  await post('/players/name', {player: b, name: nick});
  assert.deepEqual(await post('/players/device', {player: a, native: 'android'}), {name: nick});
  await profile(b, 'windows');
  for (const [player, milliseconds] of [[a, 25000], [b, 15000]]) {
    await post('/scores', {player, name: nick, seed, solutions, milliseconds, mistakes: 0});
  }
  const game = new SeededRun(seed);
  const board = {
    cards: game.board, anchors: [], milliseconds: 3000, mistakes: 0, assisted: false,
    outcome: 'solved', source: 's2', seed, solutionCards: findSet(game.board),
  };
  await post('/attempts', {player: b, attempts: [{id: '0', board}]});
  await post('/quiz-scores', {player: b, id: id(), name: nick, seconds: 30,
    difficult: false, answers: [[0, 40, 80, true]]});
  const boardScores = async () => (await (await fetch(base + '/scores?seed=' + seed)).json()).scores;
  assert.deepEqual((await boardScores()).map(row => row.device), ['Windows app', 'Android app']);
  assert.equal((await profile(a, 'android')).runs, 1);
  assert.equal((await profile(a, 'android')).quizzes, 0);
  assert.deepEqual((await post('/players/scores', {player: outsider, game: 'sets'})).scores, []);

  const {accounts} = await post('/players/merge-candidates', {player: a, name: nick});
  assert.equal(accounts.length, 1);
  assert.equal(accounts[0].device, 'Windows app');
  assert.notEqual(accounts[0].id, b);
  await submit(a, accounts[0].id);
  await post('/players/merge-requests', {player: a, target: accounts[0].id, note: ''}, 409);
  assert.equal((await requests(a)).requests[0].state, 'pending');
  assert.deepEqual((await requests(b)).requests, []);
  assert.equal((await boardScores()).length, 2);

  const code = (await post('/players/pairing', {player: b})).code;
  await post('/players/merge', {player: a, target: code});
  const linked = await profile(a, 'android');
  assert.equal(linked.name, nick);
  assert.deepEqual(linked.devices.map(row => [row.label, row.current]), [['Android app', 1], ['Windows app', 0]]);
  assert.deepEqual([linked.solved, linked.runs, linked.quizzes], [1, 1, 1]);
  assert.deepEqual((await boardScores()).map(row => [row.milliseconds, row.device]), [[25000, null]]);
  const rows = await post('/players/scores', {player: a, game: 'sets'});
  assert.deepEqual(rows.scores.map(row => [row.seed, row.milliseconds]), [[seed, 25000]]);
  assert.deepEqual((await post('/players/scores', {player: a, game: 'quiz'})).scores.map(row => row.correct), [1]);

  const updated = name();
  await post('/players/name', {player: b, name: updated});
  assert.equal((await profile(a, 'android')).name, updated);
  assert.equal((await boardScores())[0].name, updated);
});

test('admin reviews are authenticated, atomic, and decline stale requests', {skip: !adminToken}, async () => {
  const [a, b, c, d] = [id(), id(), id(), id()];
  const [aName, bName, cName, dName] = [name(), name(), name(), name()];
  for (const [player, name] of [[a, aName], [b, bName], [c, cName], [d, dName]]) {
    await post('/players/name', {player, name});
  }
  const target = async (player, name) =>
    (await post('/players/merge-candidates', {player, name})).accounts[0].id;
  await submit(a, await target(a, bName));
  await submit(c, await target(c, dName));
  const queue = await pending();
  const one = queue.find(row => row.source === aName);
  const two = queue.find(row => row.source === cName);
  await review(one.id, 'approved', 401, {Authorization: 'Bearer wrong'});
  assert.equal((await profile(a, 'android')).devices.length, 1);
  await review(one.id, 'approved');
  assert.equal((await profile(a, 'android')).devices.length, 2);
  assert.equal((await requests(a)).requests[0].state, 'approved');
  await review(one.id, 'approved', 409);
  const code = (await post('/players/pairing', {player: a})).code;
  await post('/players/merge', {player: c, target: code});
  await review(two.id, 'approved', 409);
  assert.equal((await profile(d, 'android')).devices.length, 1);
  await review(two.id, 'declined');
  assert.equal((await requests(c)).requests[0].state, 'declined');
});
