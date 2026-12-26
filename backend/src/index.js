// Copyright (C) 2026 Florian Loitsch.
import {saveQuizScore, quizScoreQuery} from './quiz_scores.js';
import { validHandicap } from './handicap.js';
import { validAttempts, saveAttempts } from './attempts.js';
import { savePlayerName, totalSetsQuery } from './set_totals.js';
import { DurableObject } from 'cloudflare:workers';
import { SeededRun, seededBoards, validName, validPlayer, validSeed, validateScore } from './game.js';
import { findMergeCandidates, mergeRequests, pendingMerges, requestMerge, reviewMerge } from './merge_requests.js';
import { readReviewInbox } from './review_inbox.js';
import { adminHeaders, adminPage, adminScript, authorizedAdmin } from './merge_admin.js';
import { deviceLabel, seeDevice, profile, profileName, profileScores } from './profiles.js';
import { registerDevice, deviceCount, pairingCode, linkDevices, scoreQuery, insertScoreQuery, existingScoreQuery, dailyGuestName } from './players.js';

const headers = {
  'Access-Control-Allow-Origin': '*',
  'Access-Control-Allow-Methods': 'GET, POST, OPTIONS',
  'Access-Control-Allow-Headers': 'Content-Type',
  'Cache-Control': 'no-store',
};
const json = (body, status = 200) => Response.json(body, { status, headers });
async function readJson(request, maximum = 8192) {
  const reader = request.body?.getReader();
  if (!reader) throw new Error('Missing body');
  let size = 0;
  const chunks = [];
  while (true) {
    const { done, value } = await reader.read();
    if (done) break;
    size += value.length;
    if (size > maximum) { await reader.cancel(); throw new Error('Request too large'); }
    chunks.push(value);
  }
  const bytes = new Uint8Array(size);
  let offset = 0;
  for (const chunk of chunks) { bytes.set(chunk, offset); offset += chunk.length; }
  return JSON.parse(new TextDecoder().decode(bytes));
}

export default {
  async fetch(request, env) {
    if (request.method === 'OPTIONS') return new Response(null, { headers });
    const url = new URL(request.url);
    try {
      if (request.method === 'GET' && url.pathname === '/players/merge-admin')
        return new Response(adminPage, {headers: {...adminHeaders, 'Content-Type': 'text/html; charset=utf-8'}});
      if (request.method === 'GET' && url.pathname === '/players/merge-admin.js')
        return new Response(adminScript, {headers: {...adminHeaders, 'Content-Type': 'text/javascript; charset=utf-8'}});
      if (url.pathname === '/players/merge-inbox' && request.method === 'POST') {
        const body = await readJson(request);
        const result = await readReviewInbox(env.DB, body?.key, body?.summary === true);
        return Response.json(result, {status: result.status ?? 200, headers: adminHeaders});
      }
      if (url.pathname === '/players/merge-admin/api' && ['GET', 'POST'].includes(request.method)) {
        const adminJson = (body, status = 200) => Response.json(body, {status, headers: adminHeaders});
        if (!env.TRIO_MERGE_ADMIN_TOKEN)
          return adminJson({error: 'Set the TRIO_MERGE_ADMIN_TOKEN Worker secret to enable review.'}, 503);
        if (!await authorizedAdmin(request, env.TRIO_MERGE_ADMIN_TOKEN))
          return adminJson({error: 'Invalid admin token.'}, 401);
        const result = request.method === 'GET'
          ? await pendingMerges(env.DB) : await reviewMerge(env.DB, await readJson(request));
        return adminJson(result, result.status ?? 200);
      }
      if (request.method === 'POST' && ['/players/merge-candidates', '/players/merge-requests'].includes(url.pathname)) {
        const body = await readJson(request);
        if (!validPlayer(body?.player)) return json({error: 'Invalid player'}, 400);
        const result = url.pathname === '/players/merge-candidates'
          ? await findMergeCandidates(env.DB, body.player, body.name)
          : body.target == null
            ? await mergeRequests(env.DB, body.player)
            : await requestMerge(env.DB, body);
        return json(result, result.status ?? 200);
      }
      if (url.pathname === '/quiz-scores' && request.method === 'POST') {
        const result = await saveQuizScore(env.DB, await readJson(request, 131072));
        return json(result, result.status ?? 200);
      }
      if (url.pathname === '/quiz-scores' && request.method === 'GET') {
        const seconds = Number(url.searchParams.get('seconds'));
        const difficult = url.searchParams.get('difficult');
        if (![30, 60, 180].includes(seconds) || !['true', 'false'].includes(difficult))
          return json({error: 'Invalid recognition mode'}, 400);
        const unique = url.searchParams.get('unique') !== 'false';
        const {results} = await env.DB.prepare(quizScoreQuery(unique)).bind(seconds, Number(difficult === 'true')).all();
        return json({scores: results});
      }
      if (url.pathname === '/players/name' && request.method === 'POST') {
        const body = await readJson(request);
        if (!validPlayer(body?.player) || !validName(body?.name))
          return json({ error: 'Invalid player or nickname' }, 400);
        await savePlayerName(env.DB, body.player, body.name);
        return json({ ok: true });
      }
      if (url.pathname === '/scores/total-sets' && request.method === 'GET') {
        const { results } = await env.DB.prepare(totalSetsQuery).all();
        return json({ scores: results });
      }
      if (request.method === 'POST' && ['/players/device', '/players/profile',
          '/players/scores'].includes(url.pathname)) {
        const body = await readJson(request);
        if (!validPlayer(body?.player)) return json({error: 'Invalid player'}, 400);
        if (url.pathname === '/players/scores') {
          if (!['sets', 'quiz'].includes(body.game) ||
              (body.before != null && (!Number.isSafeInteger(body.before) || body.before < 1)))
            return json({error: 'Invalid score page'}, 400);
          return json(await profileScores(env.DB, body.player, body.game, body.before));
        }
        await seeDevice(env.DB, body.player, deviceLabel(request.headers.get('User-Agent') ?? '', body.native));
        return json(url.pathname === '/players/profile'
          ? await profile(env.DB, body.player) : {name: await profileName(env.DB, body.player)});
      }
      if (url.pathname === '/players/pairing' && request.method === 'POST') {
        const body = await readJson(request);
        if (!validPlayer(body?.player)) return json({ error: 'Invalid player' }, 400);
        const code = await pairingCode(env.DB, body.player);
        return json({ code, devices: await deviceCount(env.DB, body.player) });
      }
      if (url.pathname === '/players/code' && request.method === 'POST') {
        const body = await readJson(request);
        if (!validPlayer(body?.player)) return json({ error: 'Invalid player' }, 400);
        await registerDevice(env.DB, body.player);
        return json({ code: body.player, devices: await deviceCount(env.DB, body.player) });
      }
      if (url.pathname === '/players/merge' && request.method === 'POST') {
        const result = await linkDevices(env.DB, await readJson(request));
        return json(result, result.status ?? 200);
      }
      if (url.pathname === '/attempts' && request.method === 'POST') {
        const body = await readJson(request);
        if (!validAttempts(body)) return json({ error: 'Invalid board history' }, 400);
        await saveAttempts(env.DB, body);
        return json({ ok: true });
      }
      if (url.pathname === '/scores' && request.method === 'GET') {
        const seed = url.searchParams.get('seed');
        if (seed && !validSeed(seed)) return json({ error: 'Invalid seed' }, 400);
        const unique = url.searchParams.get('unique') !== 'false';
        // Older apps do not send a mode and get the five-set sprint.
        const mode = url.searchParams.get('mode') ?? 's2';
        if (!['s2', '1m', '3m'].includes(mode)) return json({ error: 'Invalid mode' }, 400);
        const statement = env.DB.prepare(scoreQuery(unique, !!seed, mode));
        const { results } = await (seed ? statement.bind(seed) : statement).all();
        const scores = await Promise.all(results.map(async ({identity, ...score}) =>
          score.name === null ? {...score, name: await dailyGuestName(identity), device: null} : score));
        return json({ scores });
      }
      if (url.pathname === '/scores' && request.method === 'POST') {
        const body = await readJson(request);
        if (!validateScore(body)) return json({ error: 'Invalid score or solutions' }, 400);
        const sets = body.solutions.length;
        const result = await env.DB.prepare(insertScoreQuery)
          .bind(body.player, body.name.trim(), body.seed, body.milliseconds, body.mistakes, sets,
            body.seed, body.player, body.player).run();
        if (!result.meta.changes) {
          const previous = await env.DB.prepare(existingScoreQuery)
            .bind(body.seed, body.player, body.player).first();
          // Retrying a timed-out submission is safe; a better replay cannot replace it.
          if (!previous || previous.milliseconds !== body.milliseconds || previous.mistakes !== body.mistakes ||
              previous.sets !== sets)
            return json({ error: 'This player has already submitted this seed. Replays are practice.' }, 409);
        }
        if (body.name === '') {
          const link = await env.DB.prepare('SELECT identity FROM player_links WHERE player = ?')
            .bind(body.player).first();
          return json({ok: true, guestName: await dailyGuestName(link?.identity ?? body.player)});
        }
        return json({ ok: true });
      }
      if (url.pathname === '/rooms' && request.method === 'POST') {
        const bytes = crypto.getRandomValues(new Uint8Array(6));
        const alphabet = 'ABCDEFGHJKLMNPQRSTUVWXYZ23456789';
        const code = Array.from(bytes, b => alphabet[b % alphabet.length]).join('');
        const room = env.ROOMS.get(env.ROOMS.idFromName(code));
        const response = await room.fetch(new Request('https://room/create', { method: 'POST' }));
        if (!response.ok) return json({ error: 'Please try creating a room again.' }, 409);
        return json({ room: code });
      }
      const match = url.pathname.match(/^\/rooms\/([A-Z0-9]{6})$/);
      if (match && request.method === 'GET') {
        return env.ROOMS.get(env.ROOMS.idFromName(match[1])).fetch(request);
      }
      return json({ error: 'Not found' }, 404);
    } catch (error) {
      if (error instanceof SyntaxError || ['Missing body', 'Request too large'].includes(error.message))
        return json({ error: 'Invalid request' }, 400);
      console.error(error);
      return json({ error: 'Service unavailable. Please retry.' }, 503);
    }
  },
};

export class RaceRoom extends DurableObject {
  constructor(ctx, env) {
    super(ctx, env);
    this.ctx = ctx;
    ctx.blockConcurrencyWhile(async () => { this.game = await ctx.storage.get('game'); });
  }
  async save() { await this.ctx.storage.put('game', this.game); }
  async schedule() {
    const now = Date.now();
    const times = [this.game.expires, this.game.startAt,
      ...this.game.players.map(p => p.pendingPick?.dueAt).filter(Boolean).map(t => Math.max(t, now + 1))].filter(t => t > now);
    await this.ctx.storage.setAlarm(Math.min(...times));
  }
  connected(token) {
    return this.ctx.getWebSockets(token).some(socket => socket.readyState === WebSocket.OPEN);
  }
  async fetch(request) {
    if (new URL(request.url).pathname === '/create') {
      if (this.game) return json({ error: 'Room already exists' }, 409);
      const seed = 's2-' + crypto.getRandomValues(new Uint32Array(1))[0].toString(16).padStart(8, '0');
      this.game = { seed, mode: 'shared', solutions: [], players: [], startAt: null, winner: null, ended: false, expires: Date.now() + 3600000 };
      await this.save();
      await this.ctx.storage.setAlarm(this.game.expires);
      return json({ ok: true });
    }
    if (!this.game || Date.now() >= this.game.expires) return json({ error: 'Room expired or does not exist' }, 404);
    if (request.headers.get('Upgrade')?.toLowerCase() !== 'websocket') return json({ error: 'WebSocket required' }, 400);
    const url = new URL(request.url);
    const token = url.searchParams.get('player');
    const name = url.searchParams.get('name');
    if (!validPlayer(token) || !validName(name)) return json({ error: 'Invalid player' }, 400);
    let player = this.game.players.find(p => p.token === token);
    if (!player) {
      if (this.game.players.length >= 2 || this.game.startAt || this.game.ended) return json({ error: 'Room is full or finished' }, 409);
      player = { token, name: name.trim(), progress: 0, mistakes: 0, ready: false, solutions: [] };
      this.game.players.push(player);
      await this.save();
    }
    for (const socket of this.ctx.getWebSockets(token)) socket.close(4001, 'Joined on another connection');
    const pair = new WebSocketPair();
    this.ctx.acceptWebSocket(pair[1], [token]);
    pair[1].serializeAttachment({ token });
    if (this.startRematchIfReady()) {
      await this.save();
      await this.schedule();
    }
    this.broadcast();
    return new Response(null, { status: 101, webSocket: pair[0] });
  }
  startRematchIfReady() {
    if (!this.game.ended || this.game.players.length !== 2 ||
        !this.game.players.every(p => p.rematchReady && this.connected(p.token))) return false;
    this.game.seed = 's2-' + crypto.getRandomValues(new Uint32Array(1))[0].toString(16).padStart(8, '0');
    this.game.solutions = [];
    this.game.winner = null;
    this.game.ended = false;
    this.game.startAt = Date.now() + 3000;
    this.game.expires = Date.now() + 3600000;
    for (const p of this.game.players) {
      p.progress = 0;
      p.mistakes = 0;
      p.solutions = [];
      p.ready = true;
      p.rematchReady = false;
      p.hidden = [];
      p.revealAt = null;
      p.pendingPick = null;
    }
    return true;
  }
  runFor(player) {
    const shared = this.game.mode === 'shared';
    const run = new SeededRun(this.game.seed, shared ? {target: Infinity} : {});
    if (shared) {
      for (const solution of this.game.solutions) run.pick(solution);
      return run;
    }
    // Rooms already in progress at deployment retain their original boards.
    if (this.game.seed.startsWith('s1-')) {
      run.progress = player.progress;
      run.board = seededBoards(this.game.seed)[player.progress] ?? [];
    } else {
      for (const solution of player.solutions) run.pick(solution);
    }
    return run;
  }
  state(token) {
    const game = this.game;
    const own = game.players.find(p => p.token === token);
    const started = game.startAt && Date.now() >= game.startAt;
    return { type: 'state', now: Date.now(), startAt: game.startAt, ended: game.ended,
      mode: game.mode ?? 'race',
      round: game.mode === 'shared' ? game.solutions.length : own?.progress ?? 0,
      winner: game.winner, you: game.players.indexOf(own),
      seed: game.ended ? game.seed : null,
      validationAt: own?.pendingPick?.dueAt ?? null,
      board: started && !game.ended ? this.runFor(own).board : [],
      players: game.players.map(p => ({ name: p.name, progress: p.progress, mistakes: p.mistakes,
        handicapMs: p.handicapMs ?? 0, medianMs: p.medianMs ?? null, sampleCount: p.sampleCount ?? 0,
        ready: p.ready, rematchReady: p.rematchReady ?? false, connected: this.connected(p.token) })),
    };
  }
  broadcast() {
    for (const socket of this.ctx.getWebSockets()) {
      try { socket.send(JSON.stringify(this.state(socket.deserializeAttachment().token))); } catch (_) { /* closed */ }
    }
  }
  validatePick(player, data) {
    const shared = this.game.mode === 'shared';
    const round = shared ? this.game.solutions.length : player.progress;
    if (data.round !== round || this.game.ended) return;
    const run = this.runFor(player);
    if (run.pick(data.cards)) {
      if (shared) {
        this.game.solutions.push(data.cards);
        for (const p of this.game.players) p.pendingPick = null;
      }
      (player.solutions ??= []).push(data.cards);
      player.progress++;
      if (player.progress === 5) {
        this.game.ended = true;
        this.game.winner = this.game.players.indexOf(player);
        for (const p of this.game.players) p.pendingPick = null;
      }
    } else {
      player.mistakes++;
      for (const socket of this.ctx.getWebSockets(player.token)) {
        try { socket.send(JSON.stringify({type: 'error', message: 'Not a set. Try again.'})); } catch (_) { /* Closed. */ }
      }
    }
  }
  validateDuePicks() {
    const due = this.game.players.filter(p => p.pendingPick?.dueAt <= Date.now())
      .sort((a, b) => a.pendingPick.dueAt - b.pendingPick.dueAt);
    for (const p of due) {
      const pick = p.pendingPick;
      p.pendingPick = null;
      if (pick) this.validatePick(p, pick);
    }
  }
  async webSocketMessage(socket, message) {
    if (typeof message !== 'string' || message.length > 2048) return;
    let data;
    try { data = JSON.parse(message); } catch (_) { return; }
    if (!data || typeof data !== 'object' || !this.game) return;
    if (Date.now() >= this.game.expires) { await this.alarm(); return; }
    const token = socket.deserializeAttachment().token;
    const player = this.game.players.find(p => p.token === token);
    if (!player) return;
    if (this.game.ended) {
      if (data.type !== 'rematch' || data.seed !== this.game.seed) return;
      player.rematchReady = true;
      this.startRematchIfReady();
      await this.save();
      await this.schedule();
      this.broadcast();
      return;
    }
    this.validateDuePicks();
    if (this.game.ended) { await this.save(); this.broadcast(); return; }
    if (data.type === 'handicap' && !this.game.startAt) {
      if (!validHandicap(data.milliseconds)) return;
      player.handicapMs = data.milliseconds;
      // A changed delay must be acknowledged again by both players.
      for (const p of this.game.players) p.ready = false;
    } else if (data.type === 'benchmark' && !this.game.startAt) {
      if (Number.isFinite(data.medianMs) && data.medianMs > 0 && data.medianMs <= 3600000 &&
          Number.isInteger(data.sampleCount) && data.sampleCount >= 5) {
        player.medianMs = data.medianMs;
        player.sampleCount = data.sampleCount;
      }
    } else if (data.type === 'ready' && !this.game.startAt) {
      player.ready = true;
      if (this.game.players.length === 2 && this.game.players.every(p => p.ready && this.connected(p.token))) {
        this.game.startAt = Date.now() + 3000;
        for (const p of this.game.players) {
          p.pendingPick = null;
        }
        await this.schedule();
      }
    } else if (data.type === 'pick' && this.game.startAt && Date.now() >= this.game.startAt) {
      if (player.pendingPick) return;
      const round = this.game.mode === 'shared' ? this.game.solutions.length : player.progress;
      if (data.round !== round) { this.broadcast(); return; }
      if (player.handicapMs > 0) {
        player.pendingPick = {round: data.round, cards: data.cards, dueAt: Date.now() + player.handicapMs};
      } else {
        this.validatePick(player, data);
      }
    } else if (data.type === 'leave') {
      if (this.game.startAt) {
        this.game.ended = true;
        this.game.winner = this.game.players.findIndex(p => p !== player);
        for (const p of this.game.players) p.pendingPick = null;
      } else {
        this.game.players = this.game.players.filter(p => p !== player);
        socket.close(1000, 'Left room');
      }
    }
    await this.save();
    await this.schedule();
    this.broadcast();
  }
  async webSocketClose(socket, code, reason) {
    // These codes describe a disconnect but cannot be sent in a close frame.
    socket.close([1005, 1006, 1015].includes(code) ? 1000 : code, reason);
    this.broadcast();
  }
  async webSocketError(socket) { socket.close(1011, 'Connection error'); }
  async alarm() {
    if (!this.game) return;
    if (Date.now() >= this.game.expires) {
      for (const socket of this.ctx.getWebSockets()) socket.close(4000, 'Room expired');
      await this.ctx.storage.deleteAll();
      this.game = undefined;
    } else {
      this.validateDuePicks();
      await this.save();
      this.broadcast();
      await this.schedule();
    }
  }
}
