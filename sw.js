const prefix =
  "freso-field-" + encodeURIComponent(self.registration.scope) + "-";
const cacheName = prefix + "v3";
const files = [
  "index.html",
  "src/main.js",
  "src/planner.js",
  "src/notebook.js",
  "src/journal-ui.js",
  "src/assistant.js",
  "assets/harvest.jpg",
  "data/markets.json",
  "data/tomato384.json",
  "src/style.css",
  "src/firebase-ai.js",
  "vendor/firebase-ai.js",
  "vendor/firebase-app.js",
  "vendor/firebase-app-check.js",
].map((p) => new URL(p, self.registration.scope).href);
self.addEventListener("install", (e) =>
  e.waitUntil(
    caches
      .open(cacheName)
      .then((c) => c.addAll(files))
      .then(() => self.skipWaiting()),
  ),
);
self.addEventListener("activate", (e) =>
  e.waitUntil(
    caches
      .keys()
      .then((keys) =>
        Promise.all(
          keys
            .filter((k) => k.startsWith(prefix) && k !== cacheName)
            .map((k) => caches.delete(k)),
        ),
      )
      .then(() => self.clients.claim()),
  ),
);
self.addEventListener("fetch", (e) => {
  const request = e.request;
  if (
    request.method !== "GET" ||
    !request.url.startsWith(self.registration.scope)
  )
    return;
  if (request.mode === "navigate") {
    // The embedded enquiry must never open the manual planner as a fallback.
    if (new URL(request.url).pathname === new URL("mobile-enquiry.html", self.registration.scope).pathname) return;
    e.respondWith(
      fetch(request).catch(() =>
        caches.open(cacheName).then((c) => c.match(files[0])),
      ),
    );
  } else if (files.includes(request.url)) {
    e.respondWith(
      fetch(request)
        .then((response) => {
          if (response.ok) {
            const copy = response.clone();
            e.waitUntil(
              caches.open(cacheName).then((c) => c.put(request, copy)),
            );
          }
          return response;
        })
        .catch(() => caches.open(cacheName).then((c) => c.match(request))),
    );
  }
});
