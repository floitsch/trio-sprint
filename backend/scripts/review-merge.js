// Copyright (C) 2026 Florian Loitsch.
import { readFile } from 'node:fs/promises';
import { pathToFileURL } from 'node:url';
import { mergeRequestId, reviewMergeStatement } from '../src/merge_requests.js';

const inboxReference = /^[0-9a-f]{64}$/;

export async function runReviewCommand(ref, query) {
  const [prefix, action, reference, extra] = ref.split('/');
  if (prefix !== 'merge-review' || extra !== undefined) throw new Error('Invalid review branch.');
  if (action === 'check' && reference === undefined) {
    await query('SELECT COUNT(*) FROM merge_review_inboxes');
    return 'Review workflow can reach the inbox database.';
  }
  if (['connect', 'disconnect'].includes(action) && inboxReference.test(reference)) {
    await query(action === 'connect'
      ? 'INSERT OR IGNORE INTO merge_review_inboxes (reference) VALUES (?)'
      : 'DELETE FROM merge_review_inboxes WHERE reference = ?', [reference]);
    return action === 'connect' ? 'Review browser connected.' : 'Review browser disconnected.';
  }
  if (['approve', 'decline'].includes(action) && mergeRequestId(reference)) {
    const state = action === 'approve' ? 'approved' : 'declined';
    const result = await query(reviewMergeStatement, [state, reference]);
    if (result.meta.changes > 0) return 'Merge request ' + state + '.';
    const existing = await query('SELECT state FROM merge_requests WHERE id = ?', [reference]);
    if (existing.results[0]?.state === state) return 'Merge request already ' + state + '.';
    throw new Error('There is no matching pending request.');
  }
  throw new Error('Invalid review operation.');
}

async function main() {
  const token = process.env.CLOUDFLARE_API_TOKEN;
  if (!token) throw new Error('The deployment credential is missing.');
  const config = JSON.parse(await readFile(new URL('../wrangler.jsonc', import.meta.url), 'utf8'));
  const database = config.d1_databases.find(entry => entry.binding === 'DB');
  const endpoint = `https://api.cloudflare.com/client/v4/accounts/${config.account_id}/d1/database/${database.database_id}/query`;
  const message = await runReviewCommand(process.env.REVIEW_REF ?? '', async (sql, params = []) => {
    const response = await fetch(endpoint, {
      method: 'POST',
      headers: {Authorization: 'Bearer ' + token, 'Content-Type': 'application/json'},
      body: JSON.stringify({sql, params}),
      signal: AbortSignal.timeout(15000),
    });
    const data = await response.json();
    if (response.ok && data.success && data.result?.[0]?.success) return data.result[0];
    if (data.errors?.some(error => error.message?.includes('Merge request accounts changed')))
      throw new Error('The accounts changed after this request was submitted.');
    throw new Error(`D1 did not complete the review operation (HTTP ${response.status}).`);
  });
  console.log(message);
}

if (process.argv[1] && import.meta.url === pathToFileURL(process.argv[1]).href) {
  main().catch(error => {
    console.error(error.message);
    process.exitCode = 1;
  });
}
