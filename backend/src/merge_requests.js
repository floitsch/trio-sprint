// Copyright (C) 2026 Florian Loitsch.
import { validName } from './game.js';
import { latestPlayerName, registerDevice } from './players.js';

const nameLookup = `WITH matches AS (
    SELECT player FROM player_names WHERE name = ? COLLATE NOCASE
    UNION SELECT player FROM scores WHERE name = ? COLLATE NOCASE
    UNION SELECT player FROM quiz_scores WHERE name = ? COLLATE NOCASE
  ), candidates AS (
    SELECT DISTINCT COALESCE(player_links.identity, matches.player) AS identity
    FROM matches LEFT JOIN player_links USING (player)
  ) SELECT identity, COALESCE((${latestPlayerName('candidates.identity')}), ?) AS name,
      label AS device, last_seen AS lastSeen
    FROM candidates LEFT JOIN player_devices ON player_devices.player = identity
    WHERE identity != COALESCE((SELECT identity FROM player_links WHERE player = ?), ?)
    ORDER BY last_seen DESC, identity LIMIT 20`;

const accountName = identity => `COALESCE((${latestPlayerName(identity)}),
  (SELECT name FROM scores
    WHERE name <> '' AND player IN (SELECT player FROM player_links WHERE identity = ${identity})
    ORDER BY id DESC LIMIT 1),
  (SELECT name FROM quiz_scores
    WHERE player IN (SELECT player FROM player_links WHERE identity = ${identity})
    ORDER BY id DESC LIMIT 1), 'Unnamed player')`;

export const mergeRequestId = value => typeof value === 'string' &&
  /^[0-9a-f]{8}-(?:[0-9a-f]{4}-){3}[0-9a-f]{12}$/.test(value);

export async function findMergeCandidates(db, player, name) {
  if (!validName(name)) return {error: 'Enter the nickname shown on the leaderboard.', status: 400};
  name = name.trim();
  const {results} = await db.prepare(nameLookup).bind(name, name, name, name, player, player).all();
  if (!results.length) return {accounts: []};
  await db.batch(results.map(row => db.prepare('INSERT OR IGNORE INTO merge_candidates (id, player) VALUES (?, ?)')
    .bind(crypto.randomUUID(), row.identity)));
  const ids = await db.batch(results.map(row => db.prepare('SELECT id FROM merge_candidates WHERE player = ?').bind(row.identity)));
  return {accounts: results.map(({name, device, lastSeen}, i) => ({id: ids[i].results[0].id, name, device, lastSeen}))};
}

export async function requestMerge(db, body) {
  if (!mergeRequestId(body.target) || typeof body.note !== 'string' || body.note.trim().length > 500)
    return {error: 'Choose an account and enter a note of at most 500 characters.', status: 400};
  const match = await db.prepare('SELECT player FROM merge_candidates WHERE id = ?').bind(body.target).first();
  if (!match) return {error: 'Account unavailable. Search again.', status: 404};
  await registerDevice(db, body.player);
  await registerDevice(db, match.player);
  const {meta} = await db.prepare(`INSERT OR IGNORE INTO merge_requests
    (id, source_player, target_player, source_identity, target_identity,
      source_devices, target_devices, source_name, target_name, note)
    SELECT ?, source.player, target.player, source.identity, target.identity,
      (SELECT COUNT(*) FROM player_links WHERE identity = source.identity),
      (SELECT COUNT(*) FROM player_links WHERE identity = target.identity),
      ${accountName('source.identity')}, ${accountName('target.identity')}, ?
    FROM player_links source, player_links target
    WHERE source.player = ? AND target.player = ? AND source.identity != target.identity
      AND target.identity = target.player
      AND (SELECT COUNT(*) FROM merge_requests WHERE source_player = source.player AND state = 'pending') < 5
      AND NOT EXISTS (SELECT 1 FROM merge_requests
        WHERE source_identity = target.identity AND target_identity = source.identity AND state = 'pending')`)
    .bind(crypto.randomUUID(), body.note.trim(), body.player, match.player).run();
  if (!meta.changes)
    return {error: 'These accounts are already linked, a request is pending, or you have too many open requests.', status: 409};
  return {ok: true};
}

export async function mergeRequests(db, player) {
  const {results} = await db.prepare(`SELECT target_name AS name, state, created_at AS createdAt
    FROM merge_requests WHERE source_player = ? ORDER BY created_at DESC, rowid DESC LIMIT 20`).bind(player).all();
  return {requests: results};
}

export async function pendingMerges(db) {
  const {results} = await db.prepare(`SELECT id, source_name AS source, target_name AS target,
      source_device.label AS sourceDevice, target_device.label AS targetDevice,
      note, created_at AS createdAt, source_devices AS sourceDevices, target_devices AS targetDevices
    FROM merge_requests LEFT JOIN player_devices source_device ON source_device.player = source_player
    LEFT JOIN player_devices target_device ON target_device.player = target_player
    WHERE state = 'pending' ORDER BY created_at, merge_requests.rowid LIMIT 100`).all();
  return {requests: results};
}

export const reviewMergeStatement = `UPDATE merge_requests SET state = ?, reviewed_at = CURRENT_TIMESTAMP
  WHERE id = ? AND state = 'pending'`;

export async function reviewMerge(db, body) {
  if (!mergeRequestId(body?.id) || !['approved', 'declined'].includes(body?.state))
    return {error: 'Invalid review.', status: 400};
  try {
    const {meta} = await db.prepare(reviewMergeStatement).bind(body.state, body.id).run();
    if (meta.changes) return {ok: true};
  } catch (error) {
    if (!String(error).includes('Merge request accounts changed')) throw error;
    return {error: 'The accounts have changed since the request. Decline it and ask the player to submit again.', status: 409};
  }
  return {error: 'This request has already been reviewed or was removed.', status: 409};
}
