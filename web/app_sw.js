// The app's own service worker: lets the PWA open with no connection (#34).
//
// Flutter no longer ships one that caches — on 3.44 its
// flutter_service_worker.js unregisters itself — and hosting sends
// `Cache-Control: no-cache`, so without this a launch with no signal gets
// nothing at all. Once the app is open, Firestore's own cache supplies the
// data and queues writes; this only has to get the app itself on screen.
//
// Two caches:
//
//  * The shell — this build's own files, fetched together when the worker
//    installs and served from the cache from then on, navigations included.
//    One version, kept whole: index.html from one deploy running
//    main.dart.js from another is a broken app, so the page is never mixed
//    from the network and the cache. A new deploy installs a new worker in
//    the background; the app offers "Update available · Reload" and the new
//    version takes over on that reload, or on the next launch.
//
//    The Firebase JS SDK this build starts with is part of it, though it
//    comes from Google's servers. The new version can take over on a launch
//    with no connection, and without its own Firebase it opens to a blank
//    screen. In the shell rather than with the CDN files below, because the
//    version still running clears those of any Firebase but its own.
//
//    So is this build's CanvasKit, Flutter's drawing engine, when a new
//    Flutter version has changed it: the same blank screen otherwise.
//
//  * The CDN — what else is loaded from Google's servers rather than from
//    ours: CanvasKit and Firebase files not in the shell, and the fallback
//    fonts. Each sits under a versioned path and never changes, so it is served
//    from the cache once it is there.
//
// Everything else — Firestore, Auth, push, any other API — is not touched:
// Firestore has its own offline handling, and a cached API answer would be
// a wrong one.
//
// web/app_sw.js is a template. The deploy fills in the four values below
// from the finished build (tool/stamp_service_worker.dart); unfilled, as
// under `flutter run`, the worker installs and does nothing.

const VERSION = '__APP_VERSION__';
const SHELL = /* __APP_SHELL__ */ [];
const FIREBASE = /* __APP_FIREBASE__ */ [];
const ENGINE = '__APP_ENGINE__';

const SHELL_CACHE = `shell-${VERSION}`;
const CDN_CACHE = 'cdn';

const CANVASKIT = 'https://www.gstatic.com/flutter-canvaskit/';

/// Where the CDN files come from. Prefixes, each followed by a version
/// directory for the two that have one.
const CDN = [
  CANVASKIT,
  'https://www.gstatic.com/firebasejs/',
  'https://fonts.gstatic.com/',
];

const stamped = !VERSION.startsWith('__');

self.addEventListener('install', (event) => {
  if (!stamped) return;
  event.waitUntil(
    (async () => {
      const cache = await caches.open(SHELL_CACHE);
      // From the network, not the browser's HTTP cache, so every file is
      // this deploy's.
      await cache.addAll(SHELL.map((path) => new Request(path, { cache: 'reload' })));
      // All of it or no install: the version already here keeps working, and
      // the browser tries again on a later visit.
      await cache.addAll(
        FIREBASE.map((url) => new Request(url, { mode: 'cors', credentials: 'omit' })),
      );
      await saveCanvasKit(cache);
      // The first install has no older version to wait for: take over now,
      // so this very visit is the one that fills the CDN cache.
      if (!self.registration.active) await self.skipWaiting();
    })(),
  );
});

self.addEventListener('activate', (event) => {
  event.waitUntil(
    (async () => {
      for (const name of await caches.keys()) {
        if (name.startsWith('shell-') && name !== SHELL_CACHE) {
          await caches.delete(name);
        }
      }
      await self.clients.claim();
    })(),
  );
});

self.addEventListener('message', (event) => {
  const data = event.data || {};
  if (data.type === 'skip-waiting') {
    // The person tapped Reload: this version takes over, and the page
    // reloads into it on `controllerchange`.
    self.skipWaiting();
  } else if (data.type === 'warm' && Array.isArray(data.urls)) {
    event.waitUntil(warm(data.urls));
  }
});

self.addEventListener('fetch', (event) => {
  if (!stamped) return;
  const request = event.request;
  if (request.method !== 'GET') return;
  const url = new URL(request.url);

  if (url.origin === self.location.origin) {
    // Hosting's own reserved paths: the sign-in helper and its iframe.
    // They have to come from the server.
    if (url.pathname.startsWith('/__/')) return;

    const path = url.pathname.replace(/^\//, '');
    if (request.mode === 'navigate') {
      // Pages of their own beside the app — privacy.html, terms.html — are
      // served directly. Anything else is a page of the app, which is
      // index.html; the router does the rest.
      const page = path.endsWith('.html') && SHELL.includes(path) ? path : 'index.html';
      event.respondWith(fromShell(page, request));
      return;
    }
    if (SHELL.includes(path)) {
      event.respondWith(fromShell(path, request));
    }
    // Anything else of ours — the licences, a CanvasKit variant served
    // locally — goes to the network as it would without a worker.
    return;
  }

  if (isCdn(request.url)) {
    event.respondWith(fromCdn(request));
  }
  // Anything else cross-origin is an API: left alone.
});

/// The shell's copy of [path], or the network's if, somehow, there is
/// none.
async function fromShell(path, request) {
  const cache = await caches.open(SHELL_CACHE);
  const hit = await cache.match(path);
  return hit || fetch(request);
}

/// This version's own copy of [url], for the CDN files it came with.
async function inShell(url) {
  const cache = await caches.open(SHELL_CACHE);
  return cache.match(url, { ignoreVary: true });
}

/// Puts this build's CanvasKit in [shell], unless the CDN cache has it.
///
/// Its path changes with the Flutter version. Which files of it are loaded
/// depends on the browser — Chrome has a smaller build of its own — so this
/// asks for the ones the versions here before were loaded with. With none
/// here yet, this is the first visit, and [warm] sees to it.
async function saveCanvasKit(shell) {
  const files = new Set();
  for (const name of await caches.keys()) {
    for (const request of await (await caches.open(name)).keys()) {
      const dir = versionDir(request.url);
      if (dir && dir.family === CANVASKIT) files.add(request.url.slice(dir.path.length));
    }
  }
  const cdn = await caches.open(CDN_CACHE);
  for (const file of files) {
    const url = `${CANVASKIT}${ENGINE}/${file}`;
    if (await cdn.match(url, { ignoreVary: true })) continue;
    // The version before may have it, in a shell that goes when this one
    // takes over.
    const response =
      (await caches.match(url, { ignoreVary: true })) ||
      (await fetch(url, { mode: 'cors', credentials: 'omit' }));
    // This engine has no such file, so nothing will ask for it. Any other
    // failure stops the install, to be tried again on a later visit.
    if (response.status === 404) continue;
    if (!response.ok) throw new Error(`${url}: ${response.status}`);
    await shell.put(url, response);
  }
}

function isCdn(url) {
  return CDN.some((prefix) => url.startsWith(prefix));
}

/// Cache first; on a miss, the network, kept for next time.
async function fromCdn(request) {
  const own = await inShell(request.url);
  if (own) return own;
  const cache = await caches.open(CDN_CACHE);
  const hit = await cache.match(request.url, { ignoreVary: true });
  if (hit) return hit;
  const response = await fetch(request);
  if (response.ok && (response.type === 'cors' || response.type === 'basic')) {
    await cache.put(request.url, response.clone());
  }
  return response;
}

/// Caches the CDN files a page has already loaded, from the list it sends.
///
/// The first visit loads CanvasKit and Firebase before this worker is
/// running, so nothing intercepted them; the page reports them once it is
/// up. They are in the browser's HTTP cache by then, so this costs little.
///
/// Also where old versions go: a CanvasKit or Firebase directory the page
/// no longer uses is a few megabytes nothing will ask for again.
async function warm(urls) {
  const wanted = urls.filter(isCdn);
  const cache = await caches.open(CDN_CACHE);
  for (const url of wanted) {
    if (await inShell(url)) continue;
    if (await cache.match(url, { ignoreVary: true })) continue;
    try {
      const response = await fetch(url, { mode: 'cors', credentials: 'omit' });
      if (response.ok) await cache.put(url, response);
    } catch (_) {
      // Offline, or the CDN refused: the next visit will try again.
    }
  }
  await prune(cache, wanted);
}

/// Drops cached CDN files from versions the page did not load, for the
/// versioned families it did — never guessing about a family it did not
/// report on.
async function prune(cache, wanted) {
  const inUse = new Map();
  for (const url of wanted) {
    const dir = versionDir(url);
    if (dir) inUse.set(dir.family, dir.path);
  }
  for (const request of await cache.keys()) {
    const dir = versionDir(request.url);
    if (dir && inUse.has(dir.family) && inUse.get(dir.family) !== dir.path) {
      await cache.delete(request);
    }
  }
}

/// "https://www.gstatic.com/firebasejs/10.12.2/firebase-app.js" →
/// family "https://www.gstatic.com/firebasejs/", path ".../10.12.2/".
function versionDir(url) {
  for (const family of CDN.slice(0, 2)) {
    if (!url.startsWith(family)) continue;
    const rest = url.slice(family.length);
    const slash = rest.indexOf('/');
    if (slash < 0) return null;
    return { family, path: family + rest.slice(0, slash + 1) };
  }
  return null;
}
