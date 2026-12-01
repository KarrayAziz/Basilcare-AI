"""Verify WildFly's hosting: one host per part, HTTPS only, both PWAs and their PKCE sign-in.

WildFly serves farmer.<domain> (Farmer PWA), admin.<domain> (Admin PWA), api.<domain> (api-1.0.war)
and iam.<domain> (iam-1.0.war), configured by the course scripts in deploy/wildfly. Run with WildFly
and MongoDB running:
    python3 deploy/hosting_smoke_test.py [--domain basilcare.test] [--password change-me-now]
    python3 deploy/hosting_smoke_test.py --domain your.domain --cafile "" --static-only   # a server, no login
Standard library only. This reads assets and signs in; it does not change user/device data.
"""
import argparse
import base64
import hashlib
import json
import secrets
import socket
import ssl
import urllib.parse

from smoke_test import DEFAULT_CAFILE, DEFAULT_DOMAIN, call, fetch, trust

ASSETS = ("scripts/app.js", "scripts/auth.js", "scripts/config.js", "scripts/api.js", "scripts/view.js",
          "scripts/dashboard.js", "styles/main.css", "pages/welcome.html", "pages/dashboard.html",
          "pages/about.html", "images/icon.svg", "sw.js")


# TLS 1.2 suites without authenticated encryption (CBC), graded WEAK by Qualys SSL Labs (OpenSSL names).
CBC_SUITES = ("ECDHE-ECDSA-AES256-SHA384:ECDHE-ECDSA-AES128-SHA256:ECDHE-ECDSA-AES256-SHA:ECDHE-ECDSA-AES128-SHA:"
              "ECDHE-RSA-AES256-SHA384:ECDHE-RSA-AES128-SHA256:ECDHE-RSA-AES256-SHA:ECDHE-RSA-AES128-SHA:"
              "AES256-SHA256:AES128-SHA256:AES256-SHA:AES128-SHA")


def accepts(hostname, version, ciphers=None):
    """True if the server completes a handshake when the client offers only `version` (and `ciphers`).

    Only the protocol is probed here; the certificate is verified by every other request of this test.
    """
    context = ssl.SSLContext(ssl.PROTOCOL_TLS_CLIENT)
    context.check_hostname = False
    context.verify_mode = ssl.CERT_NONE
    try:
        context.minimum_version = context.maximum_version = version
        if ciphers:
            context.set_ciphers(ciphers)
    except (ValueError, ssl.SSLError):
        return None  # this Python/OpenSSL cannot offer that version or those suites at all
    try:
        with socket.create_connection((hostname, 443), timeout=10) as raw:
            with context.wrap_socket(raw, server_hostname=hostname):
                return True
    except (ssl.SSLError, ConnectionResetError):
        return False


def check(domain, password, static_only=False):
    def host(name):
        return f"https://{name}.{domain}"

    for app in ("farmer", "admin"):
        root = host(app) + "/"
        status, headers, html = fetch("GET", root)
        assert status == 200 and f"BasilCare {app.title()}" in html, f"{root} -> {status}"
        assert "max-age=" in (headers.get("Strict-Transport-Security") or ""), f"{root}: no HSTS header"
        assert headers.get("X-Content-Type-Options") == "nosniff", f"{root}: no nosniff header"
        _, manifest, _ = call("GET", root + "manifest.webmanifest", expect={200})
        assert urllib.parse.urljoin(root, manifest["start_url"]) == root
        assert urllib.parse.urljoin(root, manifest["scope"]) == root
        for asset in ASSETS:
            call("GET", root + asset, expect={200})
        # The course's SPA fallback answers index.html for unknown paths, but keeps the 404 status.
        call("GET", root + "scripts/does-not-exist.js", expect={404})
        status, headers, _ = fetch("GET", f"http://{app}.{domain}/pages/about.html")
        assert status in (301, 302, 303, 307, 308), f"http://{app}.{domain} is not redirected ({status})"
        assert headers.get("Location") == root + "pages/about.html", headers.get("Location")
        print(f"[ok] {app}: {root} over HTTPS only (HSTS, port 80 redirected), assets, scoped manifest")

    # Qualys SSL Labs caps the grade of a server without TLS 1.3, and fails one that still offers 1.0/1.1.
    name = f"farmer.{domain}"
    assert accepts(name, ssl.TLSVersion.TLSv1_3), f"{name}: TLS 1.3 refused"
    assert accepts(name, ssl.TLSVersion.TLSv1_2), f"{name}: TLS 1.2 refused"
    for old in (ssl.TLSVersion.TLSv1, ssl.TLSVersion.TLSv1_1):
        assert accepts(name, old) is not True, f"{name}: {old.name} still accepted"
    assert accepts(name, ssl.TLSVersion.TLSv1_2, CBC_SUITES) is False, f"{name}: TLS 1.2 still accepts CBC suites"
    print(f"[ok] {name}: TLS 1.3 and 1.2 only, no CBC cipher suite")

    call("GET", host("api") + "/api/health", expect={200})
    _, jwks, _ = call("GET", host("iam") + "/jwk", expect={200})
    assert jwks["keys"], "the IAM publishes no key"
    _, headers, _ = fetch("GET", host("farmer") + "/api/health")
    assert "json" not in (headers.get("Content-Type") or ""), "the API must only answer on api.<domain>"
    print(f"[ok] API on {host('api')}/api, IAM on {host('iam')}, neither on the PWA hosts")

    _, headers, _ = fetch("GET", host("api") + "/api/health", {"Origin": host("farmer")})
    assert headers.get("Access-Control-Allow-Origin"), "no CORS answer for the Farmer PWA"
    status, headers, _ = fetch("OPTIONS", host("api") + "/api/me", {
        "Origin": host("admin"), "Access-Control-Request-Method": "GET",
        "Access-Control-Request-Headers": "authorization"})
    assert status in (200, 204), f"CORS preflight -> {status}"
    assert "authorization" in (headers.get("Access-Control-Allow-Headers") or "").lower()
    _, headers, _ = fetch("GET", host("api") + "/api/health", {"Origin": "https://elsewhere.example"})
    assert not headers.get("Access-Control-Allow-Origin"), "CORS must not answer other sites"
    _, headers, _ = fetch("GET", host("iam") + "/jwk", {"Origin": host("admin")})
    assert headers.get("Access-Control-Allow-Origin"), "no CORS answer from the IAM for the Admin PWA"
    call("GET", host("api") + "/api/me", expect={401})
    call("POST", host("api") + "/api/assistant/ask", body={"question": "basil light"}, expect={401})
    print("[ok] CORS answered by WildFly for the PWA hosts only; API and assistant refuse anonymous calls")

    if static_only:
        print("HOSTING SMOKE TEST PASSED (static checks only)")
        return
    for app in ("farmer", "admin"):
        redirect = host(app) + "/"
        verifier = secrets.token_urlsafe(32)
        challenge = base64.urlsafe_b64encode(hashlib.sha256(verifier.encode()).digest()).rstrip(b"=").decode()
        state = secrets.token_urlsafe(16)
        client = f"basilcare-pwa-{app}"
        query = urllib.parse.urlencode({
            "client_id": client, "redirect_uri": redirect, "response_type": "code",
            "code_challenge": challenge, "code_challenge_method": "S256", "state": state})
        _, _, location = call("POST", host("iam") + "/login?" + query,
                              form={"username": "admin", "password": password}, expect={303})
        returned = urllib.parse.urlparse(location)
        assert returned.scheme + "://" + returned.netloc + returned.path == redirect, location
        parameters = urllib.parse.parse_qs(returned.query)
        assert parameters["state"] == [state]
        _, result, _ = call("POST", host("iam") + "/oauth/token", form={
            "grant_type": "authorization_code", "client_id": client, "redirect_uri": redirect,
            "code": parameters["code"][0], "code_verifier": verifier}, expect={200})
        # The API checks the token with the keys it reads from https://iam.<domain>/jwk.
        _, me, _ = call("GET", host("api") + "/api/me", token=result["access_token"], expect={200})
        assert me["username"] == "admin" and me["admin"] is True, json.dumps(me)
        print(f"[ok] {app}: PKCE sign-in returns to {redirect}, token accepted by the API")
    print("HOSTING SMOKE TEST PASSED")


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    parser.add_argument("--domain", default=DEFAULT_DOMAIN, help="farmer., admin., api. and iam.<domain>")
    parser.add_argument("--cafile", default=DEFAULT_CAFILE, help='certificate to trust ("" = system authorities)')
    parser.add_argument("--password", default="change-me-now", help="ADMIN_PASSWORD of the IAM")
    parser.add_argument("--static-only", action="store_true", help="skip the sign-in; check hosting only")
    args = parser.parse_args()
    trust(args.cafile)
    check(args.domain, args.password, args.static_only)
