# Frontoffice — Farmer PWA

Served by WildFly at <https://farmer.basilcare.test/> (its own virtual host, `add-host` configuration). Start the Compose stack as documented
in [deploy/](../../deploy/README.md); no separate frontend server is required.

The app calls `https://api.<domain>/api` and `https://iam.<domain>` ([`scripts/config.js`](scripts/config.js)
derives them from its own host name), returns to `https://farmer.<domain>/` after login, and keeps its token, PKCE verifier, installed-app scope and offline cache separate from
the Admin app. Backend endpoints still enforce the actual role permissions.

The **Assistant** route requires sign-in and calls the protected `/api/assistant/ask`
endpoint. It displays plain answer text and approved source links. The Gemini key is
never loaded by frontend code. See `docs/farmer-assistant.md` at the repository root for
startup and scope. Requests are not cached and conversations are not persisted.
