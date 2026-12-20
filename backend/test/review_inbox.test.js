// Copyright (C) 2026 Florian Loitsch.
import test from 'node:test';
import assert from 'node:assert/strict';
import { createHash, randomBytes, randomUUID } from 'node:crypto';
import { readdirSync, readFileSync } from 'node:fs';
import { DatabaseSync } from 'node:sqlite';
import { readReviewInbox } from '../src/review_inbox.js';
import { runReviewCommand } from '../scripts/review-merge.js';

function database(t) {
  const sqlite = new DatabaseSync(':memory:');
  t.after(() => sqlite.close());
  const migrations = new URL('../migrations/', import.meta.url);
  for (const file of readdirSync(migrations).sort()) {
    sqlite.exec(readFileSync(new URL(file, migrations), 'utf8'));
  }
  const query = async (sql, params = []) => {
    const statement = sqlite.prepare(sql);
    if (sql.startsWith('SELECT')) return {results: statement.all(...params)};
    return {meta: statement.run(...params)};
  };
  const db = {
    prepare(sql) {
      return {
        all: () => query(sql),
        first: async () => (await query(sql)).results[0],
        bind: (...params) => ({first: async () => (await query(sql, params)).results[0]}),
      };
    },
  };
  return {sqlite, query, db};
}

test('only the connected browser can see private requests and its badge count', async t => {
  const {sqlite, query, db} = database(t);
  const a = 'a'.repeat(48), b = 'b'.repeat(48);
  const key = randomBytes(24).toString('hex');
  const code = createHash('sha256').update(key).digest('hex');
  const request = randomUUID();
  await query('INSERT INTO player_links VALUES (?, ?), (?, ?)', [a, a, b, b]);
  await query(`INSERT INTO merge_requests
    (id, source_player, target_player, source_identity, target_identity,
      source_devices, target_devices, source_name, target_name, note)
    VALUES (?, ?, ?, ?, ?, 1, 1, 'Player A', 'Player B', 'Private note')`, [request, a, b, a, b]);

  assert.deepEqual(await readReviewInbox(db, key, true), {connected: false});
  assert.equal(await runReviewCommand('merge-review/connect/' + code, query), 'Review browser connected.');
  assert.equal((await readReviewInbox(db, code, false)).status, 400);
  assert.deepEqual(await readReviewInbox(db, randomBytes(24).toString('hex'), false), {connected: false});
  assert.deepEqual(await readReviewInbox(db, key, true), {connected: true, pending: 1});
  assert.equal((await readReviewInbox(db, key, false)).requests[0].note, 'Private note');

  assert.equal(await runReviewCommand('merge-review/approve/' + request, query), 'Merge request approved.');
  assert.equal(sqlite.prepare('SELECT identity FROM player_links WHERE player = ?').get(a).identity, b);
  assert.equal(await runReviewCommand('merge-review/approve/' + request, query), 'Merge request already approved.');
  await assert.rejects(runReviewCommand('merge-review/decline/' + request, query), /no matching pending request/);
  assert.deepEqual(await readReviewInbox(db, key, true), {connected: true, pending: 0});
  await runReviewCommand('merge-review/disconnect/' + code, query);
  assert.deepEqual(await readReviewInbox(db, key, false), {connected: false});
});

test('unsupported branch names cannot execute SQL', async () => {
  for (const ref of ['main', 'merge-review/approve/invalid', 'merge-review/connect/nope',
    'merge-review/check/extra', 'merge-review/approve/' + randomUUID() + '/extra']) {
    await assert.rejects(runReviewCommand(ref, () => assert.fail('Unexpected query')), /Invalid review/);
  }
});
