// Copyright (C) 2026 Florian Loitsch.
import { pendingMerges } from './merge_requests.js';

const inboxKeyPattern = /^[0-9a-f]{48}$/;

export async function readReviewInbox(db, key, summary) {
  if (typeof key !== 'string' || !inboxKeyPattern.test(key))
    return {error: 'Invalid review browser.', status: 400};
  const digest = new Uint8Array(await crypto.subtle.digest('SHA-256', new TextEncoder().encode(key)));
  const reference = Array.from(digest, byte => byte.toString(16).padStart(2, '0')).join('');
  const linked = await db.prepare('SELECT 1 FROM merge_review_inboxes WHERE reference = ?').bind(reference).first();
  if (!linked) return {connected: false};
  if (!summary) return {connected: true, ...(await pendingMerges(db))};
  const count = await db.prepare("SELECT COUNT(*) AS pending FROM merge_requests WHERE state = 'pending'").first();
  return {connected: true, pending: count.pending};
}
