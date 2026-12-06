// Copyright (C) 2026 Florian Loitsch.
import assert from 'node:assert/strict';
import {readFile} from 'node:fs/promises';
import {createServer} from 'node:http';
import {test} from 'node:test';
import {chromium} from 'playwright-core';

const web = new URL('../../build/web/', import.meta.url);
const contentTypes = {
  html: 'text/html',
  js: 'text/javascript',
  json: 'application/json',
  wasm: 'application/wasm',
};

test('all twelve cards stay visible and tappable when mobile browser chrome grows', async t => {
  const server = createServer(async (request, response) => {
    try {
      const {pathname} = new URL(request.url, 'http://localhost');
      const file = pathname === '/' ? 'index.html' : pathname.slice(1);
      const contents = await readFile(new URL('./' + file, web));
      response.setHeader('Content-Type', contentTypes[file.split('.').at(-1)] ?? 'application/octet-stream');
      response.end(contents);
    } catch (_) {
      response.writeHead(404).end();
    }
  });
  await new Promise(resolve => server.listen(0, '127.0.0.1', resolve));
  t.after(() => new Promise(resolve => server.close(resolve)));
  const browser = await chromium.launch(process.env.CHROME_EXECUTABLE
    ? {executablePath: process.env.CHROME_EXECUTABLE} : {channel: 'chrome'});
  t.after(() => browser.close());

  const page = await browser.newPage({
    viewport: {width: 390, height: 844},
    deviceScaleFactor: 3,
    isMobile: true,
    hasTouch: true,
    userAgent: 'Mozilla/5.0 (iPhone; CPU iPhone OS 18_0 like Mac OS X) AppleWebKit/605.1.15 (KHTML, like Gecko) CriOS/142.0.0.0 Mobile/15E148 Safari/604.1',
    serviceWorkers: 'block',
  });
  await page.addInitScript(() => {
    Object.defineProperty(navigator, 'platform', {value: 'iPhone'});
    // Simulate browser bars taking space without resizing the layout viewport.
    window.setVisibleHeightForTest = height => {
      Object.defineProperty(visualViewport, 'height', {configurable: true, value: height});
      visualViewport.dispatchEvent(new Event('resize'));
    };
    window.setVisibleHeightForTest(668);
  });
  await page.goto(`http://127.0.0.1:${server.address().port}/`);
  async function tapCenter(locator) {
    await locator.waitFor({state: 'attached'});
    const box = await locator.boundingBox();
    assert.ok(box);
    await page.touchscreen.tap(box.x + box.width / 2, box.y + box.height / 2);
  }
  await tapCenter(page.locator('flt-semantics-placeholder'));
  await page.getByRole('button', {name: 'Start run', exact: true}).tap();

  const cardPattern = /^\d (red|green|purple) /;
  const cards = page.getByRole('button', {name: cardPattern});
  await cards.nth(11).waitFor();
  const labels = () => cards.evaluateAll(elements => elements.map(el => el.textContent));
  const initialLabels = await labels();
  assert.equal(initialLabels.length, 12);
  const selected = cards.and(page.locator('[aria-current="true"]'));
  await tapCenter(cards.last());
  await selected.waitFor();

  for (const height of [668, 535, 668]) {
    await page.evaluate(height => window.setVisibleHeightForTest(height), height);
    await page.waitForFunction(height => {
      const view = document.querySelector('flutter-view');
      const cards = [...view.querySelectorAll('flt-semantics[role="button"]')]
        .filter(el => /^\d (red|green|purple) /.test(el.textContent));
      return view.getBoundingClientRect().height === height && cards.length === 12 &&
        cards.every(card => card.getBoundingClientRect().bottom <= height + 1);
    }, height);
    assert.deepEqual(await labels(), initialLabels);
    assert.equal(await selected.textContent(), initialLabels.at(-1));
    if (height === 535) {
      await tapCenter(cards.last());
      await selected.waitFor({state: 'detached'});
      await tapCenter(cards.last());
      await selected.waitFor();
    }
  }
  await tapCenter(cards.last());
  await selected.waitFor({state: 'detached'});
});
