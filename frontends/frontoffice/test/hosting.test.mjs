import { test } from "node:test";
import assert from "node:assert/strict";
import fs from "node:fs/promises";
import vm from "node:vm";

// WildFly serves each part on its own host (deploy/wildfly): farmer., admin., api. and iam.<domain>.
const folders = { farmer: "frontoffice", admin: "backoffice" };
const domain = "basilcare.example";
const host = (name) => `https://${name}.${domain}`;

function locationOf(url) {
    const { protocol, hostname, port, origin } = new URL(url);
    return { protocol, hostname, port, origin, search: "" };
}

test("config.js finds the API and the IAM next to the app's own host", async () => {
    for (const [page, api, iam] of [
        ["https://farmer.basilcare.test/", "https://api.basilcare.test/api", "https://iam.basilcare.test"],
        ["https://admin.example.org:8443/#/devices", "https://api.example.org:8443/api", "https://iam.example.org:8443"],
    ]) {
        globalThis.window = { location: locationOf(page) };
        try {
            const source = await fs.readFile(new URL("../scripts/config.js", import.meta.url), "utf8");
            // a data: URL is a new module each time, so each page gets its own evaluation
            const config = await import("data:text/javascript;base64," + Buffer.from(source + `//${page}`).toString("base64"));
            assert.equal(config.API, api);
            assert.equal(config.IAM, iam);
        } finally {
            delete globalThis.window;
        }
    }
    assert.equal(await fs.readFile(new URL("../../backoffice/scripts/config.js", import.meta.url), "utf8"),
        await fs.readFile(new URL("../scripts/config.js", import.meta.url), "utf8"), "both apps share the same config.js");
});

test("both apps keep their own redirect addresses, PKCE secrets and login sessions", async () => {
    const saved = new Map();
    let destination;
    let replaced;
    globalThis.window = {
        location: {},
        history: { replaceState: (_state, _title, url) => { replaced = url; } },
    };
    globalThis.sessionStorage = {
        getItem: (key) => saved.get(key) ?? null,
        setItem: (key, value) => saved.set(key, value),
        removeItem: (key) => saved.delete(key),
    };
    const originalFetch = globalThis.fetch;
    const modules = {};
    try {
        for (const app of ["farmer", "admin"]) {
            const root = `${host(app)}/`;
            window.location = { ...locationOf(root), assign: (url) => { destination = url; } };
            const config = new URL(`../../${folders[app]}/scripts/config.js`, import.meta.url).href;
            const source = await fs.readFile(new URL(`../../${folders[app]}/scripts/auth.js`, import.meta.url), "utf8");
            const code = source.replaceAll("import.meta.url", JSON.stringify(root + "scripts/auth.js"))
                .replace('from "./config.js"', `from ${JSON.stringify(config)}`);
            const auth = await import("data:text/javascript;base64," + Buffer.from(code).toString("base64"));
            modules[app] = auth;
            await auth.signIn();
            const login = new URL(destination);
            assert.equal(login.origin + login.pathname, `${host("iam")}/authorize`);
            assert.equal(login.searchParams.get("redirect_uri"), root);
            const pending = JSON.parse(saved.get(`basilcare-pwa-${app}.pkce`));
            window.location.search = "?" + new URLSearchParams({ code: "test-code", state: pending.state });
            const token = Buffer.from(JSON.stringify({ exp: 4102444800 })).toString("base64url");
            const pass = `header.${token}.${app}`;
            globalThis.fetch = async (address, request) => {
                assert.equal(address, `${host("iam")}/oauth/token`);
                assert.equal(request.body.get("redirect_uri"), root);
                assert.equal(request.body.get("code_verifier"), pending.verifier);
                return { ok: true, json: async () => ({ access_token: pass }) };
            };
            await auth.handleRedirect();
            assert.equal(replaced, root);
            assert.equal(auth.token(), pass);
            assert.equal(saved.has(`basilcare-pwa-${app}.pkce`), false);
        }
        assert.notEqual(modules.farmer.token(), modules.admin.token());
        modules.farmer.signOut();
        assert.equal(destination, `${host("farmer")}/`);
        assert.equal(modules.farmer.token(), null);
        assert.notEqual(modules.admin.token(), null, "Farmer logout must preserve the Admin session");
        modules.admin.signOut();
        assert.equal(destination, `${host("admin")}/`);
    } finally {
        globalThis.fetch = originalFetch;
        delete globalThis.window;
        delete globalThis.sessionStorage;
    }
});

for (const app of ["farmer", "admin"]) {
    test(`${app} offline cache stays on its own host and preserves the other app's cache`, async () => {
        const scope = `${host(app)}/`;
        const other = app === "farmer" ? "admin" : "farmer";
        const handlers = {};
        let cached;
        const deleted = [];
        const sandbox = {
            URL,
            self: { registration: { scope }, addEventListener: (event, handler) => { handlers[event] = handler; } },
            caches: {
                open: async () => ({ addAll: async (urls) => { cached = urls; } }),
                keys: async () => [`basilcare-${app}-v0`, `basilcare-${other}-v4`, "another-app"],
                delete: async (name) => { deleted.push(name); },
                match: async () => "offline content",
            },
            fetch: async () => { throw new Error("offline"); },
        };
        vm.runInNewContext(await fs.readFile(new URL(`../../${folders[app]}/sw.js`, import.meta.url), "utf8"), sandbox);
        let pending;
        handlers.install({ waitUntil: (promise) => { pending = promise; } });
        await pending;
        assert.ok(cached.length > 10);
        assert.ok(cached.every((url) => url.startsWith(scope)));
        for (const url of cached) {
            await fs.access(new URL(`../../${folders[app]}/${url.slice(scope.length) || "index.html"}`, import.meta.url));
        }
        const scripts = (await fs.readdir(new URL(`../../${folders[app]}/scripts/`, import.meta.url)))
            .map((file) => `${scope}scripts/${file}`);
        assert.deepEqual(scripts.filter((url) => !cached.includes(url)), [], "every script is cached for offline use");
        handlers.activate({ waitUntil: (promise) => { pending = promise; } });
        await pending;
        assert.deepEqual(deleted, [`basilcare-${app}-v0`]);
        for (const url of [`${host("api")}/api/me`, `${host("iam")}/oauth/token`, `${host(other)}/index.html`]) {
            handlers.fetch({ request: { method: "GET", url },
                respondWith: () => assert.fail("worker intercepted another app or a backend request") });
        }
        handlers.fetch({ request: { method: "GET", url: scope + "pages/welcome.html" },
            respondWith: (promise) => { pending = promise; } });
        assert.equal(await pending, "offline content");
        const manifest = JSON.parse(await fs.readFile(new URL(`../../${folders[app]}/manifest.webmanifest`, import.meta.url)));
        assert.equal(new URL(manifest.start_url, scope).href, scope);
        assert.equal(new URL(manifest.scope, scope).href, scope);
    });
}

