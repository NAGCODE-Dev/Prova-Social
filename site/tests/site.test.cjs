const test = require('node:test');
const assert = require('node:assert/strict');
const fs = require('node:fs');
const vm = require('node:vm');
const path = require('node:path');
const root = path.join(__dirname, '..');
const releaseUrl = 'https://github.com/NAGCODE-Dev/Prova-Social/releases';
const releaseDownload = (name) => `${releaseUrl}/download/v9.9.9/${name}`;

function releaseFixture(assets = null) {
  return {
    tag_name: 'v9.9.9',
    html_url: 'https://github.com/NAGCODE-Dev/Prova-Social/releases/tag/v9.9.9',
    assets: assets || [
      {name: 'app-arm64-v8a-release.apk', browser_download_url: releaseDownload('app-arm64-v8a-release.apk')},
      {name: 'app-armeabi-v7a-release.apk', browser_download_url: releaseDownload('app-armeabi-v7a-release.apk')},
      {name: 'app-x86_64-release.apk', browser_download_url: releaseDownload('app-x86_64-release.apk')},
    ],
  };
}

function setup({release = null, navigator = undefined} = {}) {
  const nodes = new Map();
  function node(id) {
    if (!nodes.has(id)) nodes.set(id, {textContent: '', dataset: {}, disabled: false, hidden: true,
      classList: {toggle() {}, remove() {}}, style: {setProperty(k, v) { this[k] = v; }},
      setAttribute(k, v) {this[k] = v;}, addEventListener(k, fn) {this[k] = fn;}});
    return nodes.get(id);
  }
  const answers = ['A','B','C','D'].map((a) => {const n = node(a); n.dataset.answer = a; return n;});
  const fallback = node('fallback');
  const fallbackLinks = ['arm64-v8a', 'armeabi-v7a', 'x86_64'].map((abi) => {
    const n = node(`abi-${abi}`);
    n.dataset.apkAbi = abi;
    return n;
  });
  const document = {
    querySelector(selector) {
      if (selector === '[data-apk-fallback]') return fallback;
      return node(selector);
    },
    querySelectorAll(selector) {
      if (selector === '[data-answer]') return answers;
      if (selector === '[data-step]') return [0,1,2,3].map(i => node(`step${i}`));
      if (selector === '[data-apk]') return [node('apk')];
      if (selector === '[data-apk-abi]') return fallbackLinks;
      return [];
    },
  };
  const context = {
    document,
    fetch: async () => {
      if (!release) throw new Error('offline');
      return {ok: true, json: async () => release};
    },
  };
  context.URL = URL;
  if (navigator !== undefined) context.navigator = navigator;
  vm.runInNewContext(fs.readFileSync(path.join(root, 'app.js'), 'utf8'), context);
  return {node, answers, fallback, fallbackLinks, context};
}

const waitForRelease = () => new Promise(resolve => setImmediate(resolve));

test('simulator calculates result from the selected answer and can restart', () => {
  const {node, answers} = setup();
  answers[0].click(); assert.equal(node('[data-score]').textContent, '0/1');
  assert.match(node('[data-review]').textContent, /Uma questão errada/);
  answers[2].click(); assert.equal(node('[data-score]').textContent, '1/1');
  assert.match(node('[data-review]').textContent, /Nenhum erro/);
  assert.equal(node('.score-ring').style['--score'], '100%');
  node('[data-restart]').click(); assert.equal(node('[data-step="1"] [data-next]').disabled, true);
});

test('arm64 device receives the arm64 asset', async () => {
  const {node, fallback} = setup({
    release: releaseFixture(),
    navigator: {
      userAgent: 'Mozilla/5.0 (Linux; Android 14; Pixel 8) AppleWebKit/537.36 Chrome/120 Mobile Safari/537.36',
      userAgentData: {platform: 'Android', getHighEntropyValues: async () => ({architecture: 'arm', bitness: '64'})},
    },
  });
  await waitForRelease();
  assert.equal(node('apk').href, releaseDownload('app-arm64-v8a-release.apk'));
  assert.equal(fallback.hidden, true);
});

test('high entropy values take precedence over the user agent', async () => {
  const {node} = setup({
    release: releaseFixture(),
    navigator: {
      userAgent: 'Mozilla/5.0 (Linux; Android 9; armv7) AppleWebKit/537.36 Chrome/90 Mobile Safari/537.36',
      userAgentData: {platform: 'Android', getHighEntropyValues: async () => ({architecture: 'arm', bitness: '64'})},
    },
  });
  await waitForRelease();
  assert.equal(node('apk').href, releaseDownload('app-arm64-v8a-release.apk'));
});

test('x86_64 device receives the x86_64 asset from the user agent', async () => {
  const {node} = setup({
    release: releaseFixture(),
    navigator: {userAgent: 'Mozilla/5.0 (Linux; Android 11; x86_64) AppleWebKit/537.36 Chrome/100 Mobile Safari/537.36'},
  });
  await waitForRelease();
  assert.equal(node('apk').href, releaseDownload('app-x86_64-release.apk'));
});

test('armv7 device receives the armeabi-v7a asset from the user agent', async () => {
  const {node} = setup({
    release: releaseFixture(),
    navigator: {userAgent: 'Mozilla/5.0 (Linux; Android 9; armv7) AppleWebKit/537.36 Chrome/90 Mobile Safari/537.36'},
  });
  await waitForRelease();
  assert.equal(node('apk').href, releaseDownload('app-armeabi-v7a-release.apk'));
});

test('unknown Android ABI reveals the three named links instead of arm64', async () => {
  const {node, fallback, fallbackLinks} = setup({
    release: releaseFixture(),
    navigator: {userAgent: 'Mozilla/5.0 (Linux; Android 12; SM-A115M) AppleWebKit/537.36 Chrome/110 Mobile Safari/537.36'},
  });
  await waitForRelease();
  assert.equal(node('apk').href, releaseFixture().html_url);
  assert.equal(fallback.hidden, false);
  assert.deepEqual(fallbackLinks.map(link => link.href), [
    releaseDownload('app-arm64-v8a-release.apk'),
    releaseDownload('app-armeabi-v7a-release.apk'),
    releaseDownload('app-x86_64-release.apk'),
  ]);
});

test('non-Android browsers receive the release page and the named links', async () => {
  const {node, fallback} = setup({
    release: releaseFixture(),
    navigator: {userAgent: 'Mozilla/5.0 (iPhone; CPU iPhone OS 17_0 like Mac OS X) AppleWebKit/605.1.15 Version/17.0 Mobile/15E148 Safari/604.1'},
  });
  await waitForRelease();
  assert.equal(node('apk').href, releaseFixture().html_url);
  assert.equal(fallback.hidden, false);
});

test('a release containing only armv7 is not treated as arm64', async () => {
  const onlyArmv7 = releaseFixture([
    {name: 'app-armeabi-v7a-release.apk', browser_download_url: releaseDownload('app-armeabi-v7a-release.apk')},
  ]);
  const {node, fallback, fallbackLinks} = setup({
    release: onlyArmv7,
    navigator: {userAgent: 'Mozilla/5.0 (Linux; Android 12; SM-A115M) AppleWebKit/537.36 Chrome/110 Mobile Safari/537.36'},
  });
  await waitForRelease();
  assert.equal(node('apk').href, onlyArmv7.html_url);
  assert.equal(fallback.hidden, false);
  assert.equal(fallbackLinks[1].href, releaseDownload('app-armeabi-v7a-release.apk'));
  assert.equal(fallbackLinks[0].href, onlyArmv7.html_url);
  assert.equal(fallbackLinks[2].href, onlyArmv7.html_url);
});


test('release allowlist accepts only official HTTPS GitHub release URLs', () => {
  const {context} = setup();
  assert.equal(typeof context.trustedReleaseUrl, 'function');
  for (const url of [
    releaseUrl,
    `${releaseUrl}/tag/v9.9.9`,
    releaseDownload('app-arm64-v8a-release.apk'),
  ]) assert.equal(context.trustedReleaseUrl(url), true, url);
  for (const url of [
    'http://github.com/NAGCODE-Dev/Prova-Social/releases/tag/v9.9.9',
    'https://github.com@evil.test/NAGCODE-Dev/Prova-Social/releases/tag/v9.9.9',
    'https://github.com:8443/NAGCODE-Dev/Prova-Social/releases/tag/v9.9.9',
    'https://evil.test/NAGCODE-Dev/Prova-Social/releases/tag/v9.9.9',
    'https://github.com/atacante/Prova-Social/releases/download/v9.9.9/app.apk',
    'https://github.com/NAGCODE-Dev/Prova-Social/releasesx/app.apk',
    'javascript:alert(1)',
    'not a url',
  ]) assert.equal(context.trustedReleaseUrl(url), false, url);
});

test('untrusted release metadata is ignored and links fall back to the official page', async () => {
  const {node, fallback, fallbackLinks} = setup({
    release: {
      tag_name: 'v9.9.9',
      html_url: 'https://evil.test/NAGCODE-Dev/Prova-Social/releases/tag/v9.9.9',
      assets: [
        {name: 'app-arm64-v8a-release.apk', browser_download_url: 'https://evil.test/arm64.apk'},
        {name: 'app-armeabi-v7a-release.apk', browser_download_url: 'https://evil.test/armv7.apk'},
        {name: 'app-x86_64-release.apk', browser_download_url: 'https://evil.test/x64.apk'},
      ],
    },
    navigator: {
      userAgent: 'Mozilla/5.0 (Linux; Android 14; Pixel 8) AppleWebKit/537.36 Chrome/120 Mobile Safari/537.36',
      userAgentData: {platform: 'Android', getHighEntropyValues: async () => ({architecture: 'arm', bitness: '64'})},
    },
  });
  await waitForRelease();
  assert.equal(node('apk').href, releaseUrl);
  assert.equal(fallback.hidden, false);
  assert.ok(fallbackLinks.every(link => link.href === releaseUrl));
});

test('a trusted release page is not paired with an untrusted asset URL', async () => {
  const {node, fallback, fallbackLinks} = setup({
    release: {
      tag_name: 'v9.9.9',
      html_url: releaseFixture().html_url,
      assets: [
        {name: 'app-arm64-v8a-release.apk', browser_download_url: 'https://evil.test/arm64.apk'},
      ],
    },
    navigator: {
      userAgent: 'Mozilla/5.0 (Linux; Android 14; Pixel 8) AppleWebKit/537.36 Chrome/120 Mobile Safari/537.36',
      userAgentData: {platform: 'Android', getHighEntropyValues: async () => ({architecture: 'arm', bitness: '64'})},
    },
  });
  await waitForRelease();
  assert.equal(node('apk').href, releaseFixture().html_url);
  assert.equal(fallback.hidden, false);
  assert.ok(fallbackLinks.every(link => link.href === releaseFixture().html_url));
});

test('release failure preserves usable downloads link', async () => {
  const {node, fallback, fallbackLinks} = setup();
  await waitForRelease();
  assert.equal(node('apk').href, releaseUrl);
  assert.equal(fallback.hidden, false);
  assert.ok(fallbackLinks.every(link => link.href === releaseUrl));
});

test('public proof URLs are routed to the Flutter web app', () => {
  const redirects = fs.readFileSync(path.join(root, '_redirects'), 'utf8');
  assert.match(redirects, /^\/provas\/\* \/app\/index\.html 200$/m);
});

test('the published page ships the hidden fallback with the three named ABIs', () => {
  const html = fs.readFileSync(path.join(root, 'index.html'), 'utf8');
  assert.match(html, /data-apk-fallback hidden/);
  for (const abi of ['arm64-v8a', 'armeabi-v7a', 'x86_64'])
    assert.match(html, new RegExp(`data-apk-abi="${abi}"`));
});
function luminance(hex) { const rgb = hex.match(/\w\w/g).map(v => parseInt(v,16)/255).map(v => v <= .04045 ? v/12.92 : ((v+.055)/1.055)**2.4); return rgb[0]*.2126+rgb[1]*.7152+rgb[2]*.0722; }
test('dark palette has AA text contrast on all surfaces and keyboard/reduced-motion styles', () => {
  const css = fs.readFileSync(path.join(root, 'styles.css'), 'utf8');
  for (const surface of ['101311','181c19','202521']) for (const text of ['f3f5f3','aab2ac'])
    assert.ok((luminance(text)+.05)/(luminance(surface)+.05) >= 4.5);
  assert.match(css, /focus-visible/); assert.match(css, /prefers-reduced-motion/);
  assert.match(css, /--bg:#101311/);
  const html = fs.readFileSync(path.join(root, 'index.html'), 'utf8');
  assert.doesNotMatch(html, /FUVEST|01:42:18|90%|50%|80 questões/);
});

test('correct feedback does not reuse the error callout colors', () => {
  const css = fs.readFileSync(path.join(root, 'styles.css'), 'utf8');
  assert.match(css, /\.mistake-callout\.feedback-ok\{[^}]*#0b2b1f/);
  assert.match(css, /\.mistake-callout\.feedback-ok strong\{color:#7fe3b8\}/);
});

test('answering correctly toggles the success class, wrong answer removes it', async () => {
  const toggles = [];
  const handlers = {};
  const el = (extra = {}) => ({
    textContent: '',
    disabled: false,
    hidden: true,
    dataset: {},
    style: { setProperty() {} },
    classList: { toggle() {}, remove() {} },
    setAttribute() {},
    addEventListener() {},
    ...extra,
  });
  const callout = el();
  callout.classList.toggle = (cls, force) => toggles.push([cls, force]);
  callout.classList.remove = (cls) => toggles.push([cls, false]);
  const answers = ['A', 'B', 'C', 'D'].map((a) => {
    const node = el();
    node.dataset.answer = a;
    node.addEventListener = (event, fn) => { handlers[a] = fn; };
    return node;
  });
  const steps = [0, 1, 2, 3].map(() => el());
  const singleton = el();
  const document = {
    querySelector(selector) {
      if (selector === '.mistake-callout') return callout;
      return singleton;
    },
    querySelectorAll(selector) {
      if (selector === '[data-answer]') return answers;
      if (selector === '[data-step]') return steps;
      return [];
    },
  };
  const context = {
    document,
    fetch: async () => { throw new Error('offline'); },
  };
  vm.runInNewContext(fs.readFileSync(path.join(root, 'app.js'), 'utf8'), context);

  handlers.C();
  assert.deepEqual(toggles.at(-1), ['feedback-ok', true]);
  handlers.A();
  assert.deepEqual(toggles.at(-1), ['feedback-ok', false]);
});

test('simulator body is not forced to a tall mostly-empty height', () => {
  const css = fs.readFileSync(path.join(root, 'styles.css'), 'utf8');
  assert.doesNotMatch(css, /min-height:440px/);
});

test('page states that PDFs stay on the device', () => {
  const html = fs.readFileSync(path.join(root, 'index.html'), 'utf8');
  assert.match(html, /O PDF fica no seu aparelho/);
});
