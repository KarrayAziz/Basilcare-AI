// Cache the app shell so the PWA opens offline. Change the name to force an update.
const CACHE = "basilcare-farmer-v10";
const SHELL = [
    "./", "index.html", "styles/main.css", "scripts/app.js", "scripts/auth.js",
    "scripts/config.js", "scripts/assistant.js", "pages/assistant.html", "scripts/api.js", "scripts/view.js", "scripts/dashboard.js", "manifest.webmanifest",
    "pages/welcome.html", "pages/dashboard.html", "pages/about.html", "images/icon.svg",
].map((file) => new URL(file, self.registration.scope).href);

self.addEventListener("install", (event) => {
    event.waitUntil(caches.open(CACHE).then((cache) => cache.addAll(SHELL)));
});

self.addEventListener("activate", (event) => {
    event.waitUntil(caches.keys().then((names) =>
        Promise.all(names.filter((n) => n.startsWith("basilcare-farmer-") && n !== CACHE)
            .map((n) => caches.delete(n)))));
});

// Network first (fresh data when online), cache as fallback (offline).
// Only this app's own files are handled: the API and the IAM are other hosts (api., iam.<domain>),
// so their answers are never served from the cache and old readings never look live (scope §2.3).
self.addEventListener("fetch", (event) => {
    if (event.request.method !== "GET" || !event.request.url.startsWith(self.registration.scope)) return;
    event.respondWith(fetch(event.request).catch(() => caches.match(event.request)));
});
