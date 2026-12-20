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
  </style>
  <script defer src="./merge-admin.js"></script>
</head>
<body>
  <main>
    <h1>Account merge requests</h1>
    <form>
      <label>Admin token <input type="password" autocomplete="off"></label>
      <button type="submit">Load requests</button>
    </form>
    <p id="status" role="status"></p>
    <section id="requests" aria-label="Pending requests"></section>
  </main>
</body>
</html>`;

export const adminScript = `
const form = document.querySelector('form');
const input = form.querySelector('input');
const status = document.getElementById('status');
const list = document.getElementById('requests');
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

function show(row) {
  const article = append(list, 'article', '');
  append(article, 'h2', row.source + ' → ' + row.target);
  const device = (label, count) => (label || 'Unknown device') + ' · ' + count + (count === 1 ? ' device' : ' devices');
  append(article, 'p', 'From ' + device(row.sourceDevice, row.sourceDevices) +
    '\\nInto ' + device(row.targetDevice, row.targetDevices) + '\\nRequested ' + row.createdAt + ' UTC');
  append(article, 'p', row.note || 'No note from the player.');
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
    requests.forEach(show);
  } catch (error) {
    status.textContent = error.message;
  } finally {
    form.querySelector('button').disabled = false;
  }
};`;
