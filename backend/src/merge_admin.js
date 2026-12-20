// Copyright (C) 2026 Florian Loitsch.
export const adminHeaders = {
  'Cache-Control': 'no-store',
  'X-Content-Type-Options': 'nosniff',
  'Referrer-Policy': 'no-referrer',
  'Content-Security-Policy': "default-src 'none'; script-src 'self'; style-src 'unsafe-inline'; connect-src 'self'; frame-ancestors 'none'; form-action 'none'; base-uri 'none'",
};

export async function authorizedAdmin(request, secret) {
  const credential = request.headers.get('Authorization');
  if (!secret || !credential?.startsWith('Bearer ')) return false;
  const encoder = new TextEncoder();
  const [presented, expected] = await Promise.all(
    [credential.slice(7), secret].map(value => crypto.subtle.digest('SHA-256', encoder.encode(value))),
  );
  return crypto.subtle.timingSafeEqual(presented, expected);
}

export const adminPage = `<!doctype html>
<html lang="en">
<head>
  <meta charset="utf-8">
  <meta name="viewport" content="width=device-width, initial-scale=1">
  <title>Account merge requests · Trio Sprint</title>
  <style>
    body { font: 1rem system-ui, sans-serif; color: #202a32; background: #f5f3ee; margin: 0; }
    main { max-width: 42rem; margin: auto; padding: 1.5rem; }
    h1 { font-size: 1.8rem; }
    h2 { font-size: 1.15rem; overflow-wrap: anywhere; }
    form, .actions { display: flex; flex-wrap: wrap; gap: .75rem; align-items: end; }
    label { display: grid; gap: .35rem; }
    input, button { font: inherit; padding: .6rem .8rem; border: 1px solid #49535c; border-radius: .4rem; }
    button { background: white; color: #202a32; cursor: pointer; }
    button[type=submit], .approve { background: #202a32; color: white; }
    button:disabled { opacity: .5; cursor: default; }
    article { background: white; padding: 1rem; margin: 1rem 0; border-radius: .6rem; }
    article h2 { margin-top: 0; }
    article p { white-space: pre-wrap; overflow-wrap: anywhere; }
    code { display: block; overflow-wrap: anywhere; margin: .75rem 0; }
    details { margin-top: 1.5rem; }
  </style>
  <script defer src="./merge-admin.js"></script>
</head>
<body>
  <main>
    <h1>Account merge requests</h1>
    <section id="connection" aria-label="Connect this browser">
      <p>Connect this browser to see pending requests and get a badge in Trio Sprint.</p>
      <button id="connect" type="button">Get connection code</button>
      <div id="code-box" hidden>
        <p>Send this connection code to Codex for Trio Sprint. Then refresh the page.</p>
        <code id="connection-code"></code>
      </div>
    </section>
    <button id="refresh" type="button" hidden>Refresh requests</button>
    <p id="status" role="status"></p>
    <section id="requests" aria-label="Pending requests"></section>
    <details>
      <summary>Review with a Cloudflare Worker secret</summary>
      <form>
        <label>Admin token <input type="password" autocomplete="off"></label>
        <button type="submit">Load requests</button>
      </form>
    </details>
  </main>
</body>
</html>`;

export const adminScript = `
const form = document.querySelector('form');
const input = form.querySelector('input');
const status = document.getElementById('status');
const list = document.getElementById('requests');
const connection = document.getElementById('connection');
const connect = document.getElementById('connect');
const refresh = document.getElementById('refresh');
const keyName = 'trio.merge-review-key';
const hex = bytes => Array.from(bytes, byte => byte.toString(16).padStart(2, '0')).join('');
let key;
let token;

async function request(body) {
  const response = await fetch('./merge-admin/api', {
    method: body ? 'POST' : 'GET',
    headers: {'Authorization': 'Bearer ' + token, 'Content-Type': 'application/json'},
    body: body && JSON.stringify(body),
    cache: 'no-store',
  });
  const result = await response.json();
  if (!response.ok) throw new Error(result.error);
  return result;
}

function append(parent, tag, text) {
  const element = document.createElement(tag);
  element.textContent = text;
  parent.append(element);
  return element;
}

function copyButton(parent, text, label, confirmation) {
  const button = append(parent, 'button', label);
  button.onclick = async () => {
    try {
      await navigator.clipboard.writeText(text);
      status.textContent = confirmation;
    } catch (_) {
      status.textContent = 'Select and copy the code above.';
    }
  };
}

async function connectionCode() {
  const codeBox = document.getElementById('code-box');
  const code = document.getElementById('connection-code');
  const digest = new Uint8Array(await crypto.subtle.digest('SHA-256', new TextEncoder().encode(key)));
  code.textContent = hex(digest);
  if (codeBox.hidden) copyButton(codeBox, code.textContent, 'Copy connection code', 'Connection code copied.');
  codeBox.hidden = false;
  connect.hidden = true;
}

async function loadInbox() {
  if (!key) return;
  refresh.hidden = false;
  refresh.disabled = true;
  status.textContent = 'Loading…';
  list.replaceChildren();
  try {
    const response = await fetch('./merge-inbox', {
      method: 'POST',
      headers: {'Content-Type': 'application/json'},
      body: JSON.stringify({key}),
    });
    const data = await response.json();
    if (!response.ok) throw new Error(data.error);
    connection.hidden = data.connected;
    if (data.connected) {
      status.textContent = data.requests.length
        ? 'Verify account ownership, then tell Codex the decision and the request reference.'
        : 'No pending requests.';
      data.requests.forEach(row => show(row, false));
    } else {
      await connectionCode();
      status.textContent = 'Waiting for this browser to be connected.';
    }
  } catch (error) {
    status.textContent = error.message;
  } finally {
    refresh.disabled = false;
  }
}

connect.onclick = async () => {
  connect.disabled = true;
  try {
    key ??= hex(crypto.getRandomValues(new Uint8Array(24)));
    localStorage.setItem(keyName, key);
    await connectionCode();
    await loadInbox();
  } catch (_) {
    status.textContent = 'Could not save this browser’s connection. Allow site storage and try again.';
  } finally {
    connect.disabled = false;
  }
};
refresh.onclick = loadInbox;

try {
  key = localStorage.getItem(keyName);
  if (/^[0-9a-f]{48}$/.test(key)) {
    connect.hidden = true;
    loadInbox();
  } else {
    key = null;
  }
} catch (_) {
  status.textContent = 'This browser has blocked site storage.';
}

function show(row, canReview) {
  const article = append(list, 'article', '');
  append(article, 'h2', row.source + ' → ' + row.target);
  const device = (label, count) => (label || 'Unknown device') + ' · ' + count + (count === 1 ? ' device' : ' devices');
  append(article, 'p', 'From ' + device(row.sourceDevice, row.sourceDevices) +
    '\\nInto ' + device(row.targetDevice, row.targetDevices) + '\\nRequested ' + row.createdAt + ' UTC');
  append(article, 'p', row.note || 'No note from the player.');
  if (!canReview) {
    append(article, 'code', row.id);
    copyButton(article, row.id, 'Copy request reference', 'Request reference copied.');
    return;
  }
  const actions = append(article, 'div', '');
  actions.className = 'actions';
  for (const [label, state] of [['Approve', 'approved'], ['Decline', 'declined']]) {
    const button = append(actions, 'button', label);
    if (state === 'approved') button.className = 'approve';
    button.onclick = async () => {
      if (state === 'approved' && !confirm('Merge these accounts? Confirm you know both belong to the same player.')) return;
      for (const element of actions.children) element.disabled = true;
      status.textContent = '';
      try {
        await request({id: row.id, state});
        article.remove();
        status.textContent = 'Request ' + state + '.';
      } catch (error) {
        status.textContent = error.message;
        for (const element of actions.children) element.disabled = false;
      }
    };
  }
}

form.onsubmit = async event => {
  event.preventDefault();
  token = input.value.trim() || token;
  if (!token) {
    status.textContent = 'Enter your admin token.';
    input.focus();
    return;
  }
  input.value = '';
  list.replaceChildren();
  form.querySelector('button').disabled = true;
  status.textContent = 'Loading…';
  try {
    const {requests} = await request();
    status.textContent = requests.length ? 'Verify account ownership before approving.' : 'No pending requests.';
    requests.forEach(row => show(row, true));
  } catch (error) {
    status.textContent = error.message;
  } finally {
    form.querySelector('button').disabled = false;
  }
};`;
