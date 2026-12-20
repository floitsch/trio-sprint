// Copyright (C) 2026 Florian Loitsch.
import { latestPlayerName, registerDevice } from './players.js';

const nativeLabels = {
  android: 'Android app',
  iOS: 'iOS app',
  macOS: 'macOS app',
  windows: 'Windows app',
  linux: 'Linux app',
  fuchsia: 'Fuchsia app',
};

export function deviceLabel(userAgent, native) {
  if (typeof native === 'string' && Object.hasOwn(nativeLabels, native)) return nativeLabels[native];
  const platform = /iPad/.test(userAgent) || /Macintosh.*Mobile/.test(userAgent) ? 'iPad'
    : /iPhone|iPod/.test(userAgent) ? 'iPhone'
    : /Android/.test(userAgent) ? 'Android'
    : /CrOS/.test(userAgent) ? 'ChromeOS'
    : /Windows/.test(userAgent) ? 'Windows'
    : /Macintosh/.test(userAgent) ? 'Mac'
    : /Linux/.test(userAgent) ? 'Linux' : null;
  const browser = /Edg(?:A|iOS)?\//.test(userAgent) ? 'Edge'
    : /OPR\/|OPiOS\/|Opera/.test(userAgent) ? 'Opera'
    : /SamsungBrowser\//.test(userAgent) ? 'Samsung Internet'
    : /Firefox\/|FxiOS\//.test(userAgent) ? 'Firefox'
    : /Chrome\/|CriOS\//.test(userAgent) ? 'Chrome'
    : /Safari\//.test(userAgent) ? 'Safari' : null;
  if (browser && platform) return `${browser} on ${platform}`;
  if (browser) return browser;
  return platform ? `Browser on ${platform}` : 'Web browser';
}

export async function seeDevice(db, player, label) {
  await registerDevice(db, player);
  await db.prepare(`INSERT INTO player_devices (player, label) VALUES (?, ?)
    ON CONFLICT(player) DO UPDATE SET label = excluded.label, last_seen = CURRENT_TIMESTAMP
    WHERE label != excluded.label OR last_seen < datetime('now', '-1 hour')`)
    .bind(player, label).run();
}

const linkedPlayers = `SELECT player FROM player_links
  WHERE identity = (SELECT identity FROM player_links WHERE player = ?)`;

const playerNameQuery = latestPlayerName('(SELECT identity FROM player_links WHERE player = ?)');

export async function profileName(db, player) {
  const row = await db.prepare(`SELECT (${playerNameQuery}) AS name`).bind(player).first();
  return row.name;
}

export async function profile(db, player) {
  const [deviceRows, summary] = await db.batch([
    db.prepare(`SELECT label, last_seen AS lastSeen, links.player = ? AS current
      FROM player_links links LEFT JOIN player_devices USING (player)
      WHERE links.player IN (${linkedPlayers})
      ORDER BY current DESC, last_seen DESC, links.player`).bind(player, player),
    db.prepare(`WITH members AS MATERIALIZED (${linkedPlayers})
      SELECT (${playerNameQuery}) AS name,
        (SELECT COUNT(*) FROM attempts WHERE player IN members
          AND json_extract(board, '$.outcome') = 'solved') AS solved,
        (SELECT COUNT(DISTINCT seed) FROM scores WHERE player IN members) AS runs,
        (SELECT COUNT(*) FROM quiz_scores WHERE player IN members) AS quizzes`).bind(player, player),
  ]);
  return {devices: deviceRows.results, ...summary.results[0]};
}

export async function profileScores(db, player, game, before) {
  const query = game === 'quiz'
    ? `SELECT id, seconds, difficult, correct, mistakes FROM quiz_scores
       WHERE player IN members AND id < ? ORDER BY id DESC LIMIT 26`
    : `SELECT id, seed, milliseconds, sets, mistakes FROM scores
       WHERE player IN members AND id < ? AND id IN (
         SELECT MIN(id) FROM scores WHERE player IN members GROUP BY seed
       ) ORDER BY id DESC LIMIT 26`;
  const {results} = await db.prepare(`WITH members AS MATERIALIZED (${linkedPlayers}) ${query}`)
    .bind(player, before ?? Number.MAX_SAFE_INTEGER).all();
  const scores = results.slice(0, 25);
  return {scores, next: results.length > scores.length ? scores.at(-1).id : null};
}
