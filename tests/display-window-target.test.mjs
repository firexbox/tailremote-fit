import test from 'node:test';
import assert from 'node:assert/strict';
import { viewerWindowSize, viewerWindowTarget, viewerWindowTargetSupported } from '../web/display-mode.js';

function withBrowser({ stage, innerWidth, innerHeight, dpr = 1 }, fn) {
  const prev = {
    document: globalThis.document,
    window: globalThis.window,
  };
  globalThis.document = stage === undefined ? {} : { getElementById: (id) => (id === 'stage' && stage ? { getBoundingClientRect: () => stage } : null) };
  globalThis.window = { innerWidth, innerHeight, devicePixelRatio: dpr };
  try {
    return fn();
  } finally {
    if (prev.document === undefined) delete globalThis.document;
    else globalThis.document = prev.document;
    if (prev.window === undefined) delete globalThis.window;
    else globalThis.window = prev.window;
  }
}

test('viewerWindowSize prefers the remote-desktop stage content area', () => {
  const size = withBrowser({ stage: { width: 800.4, height: 860.6 }, innerWidth: 1200, innerHeight: 1000 }, viewerWindowSize);
  assert.deepEqual(size, { width: 800, height: 861 });
});

test('viewerWindowSize falls back to innerWidth/innerHeight without a stage rect', () => {
  const size = withBrowser({ stage: null, innerWidth: 1024, innerHeight: 768 }, viewerWindowSize);
  assert.deepEqual(size, { width: 1024, height: 768 });
});

test('non-HiDPI window target snaps down to even pixels for encoder alignment', () => {
  const target = withBrowser({ stage: { width: 799, height: 825 }, innerWidth: 799, innerHeight: 825, dpr: 1 }, () =>
    viewerWindowTarget('macos', { virtual: true }),
  );
  assert.deepEqual(target, { width: 798, height: 824, hiDPI: false });
});

test('Retina window target keeps CSS logical size and selects HiDPI 2x pixels', () => {
  const target = withBrowser({ stage: { width: 1201, height: 801 }, innerWidth: 1201, innerHeight: 801, dpr: 2 }, () =>
    viewerWindowTarget('macos', { virtual: true }),
  );
  assert.deepEqual(target, { width: 1201, height: 801, hiDPI: true });
  assert.equal(viewerWindowTargetSupported('macos', target), true);
});

test('Windows window target uses physical pixels', () => {
  const target = withBrowser({ stage: { width: 801, height: 601 }, innerWidth: 801, innerHeight: 601, dpr: 2 }, () =>
    viewerWindowTarget('windows', { virtual: true }),
  );
  assert.deepEqual(target, { width: 1602, height: 1202, hiDPI: false });
});

test('window targets below the macOS virtual display minimum are rejected', () => {
  const target = withBrowser({ stage: { width: 600, height: 590 }, innerWidth: 600, innerHeight: 590, dpr: 1 }, () =>
    viewerWindowTarget('macos', { virtual: true }),
  );
  assert.deepEqual(target, { width: 600, height: 590, hiDPI: false });
  assert.equal(viewerWindowTargetSupported('macos', target), false);
  assert.equal(viewerWindowTargetSupported('macos', { width: 640, height: 600, hiDPI: false }), true);
});
