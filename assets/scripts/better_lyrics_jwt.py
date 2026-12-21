#!/usr/bin/env python3
"""Mint a Better Lyrics API token (JWT) and store it for the desktop lyrics service.

The Better Lyrics API (lyrics.api.dacubeking.com/v2/lyrics) only accepts requests
signed with a JWT minted by POST /verify-turnstile from a Cloudflare Turnstile token.
The challenge page at /challenge produces that token; a headed Chromium driven by
nodriver (EzSolver, from ~/tokenrouter-keys) solves the interaction-only widget and we
exchange the token inside the page so Cloudflare sees the same browser session.

Writes the JWT to:
  ~/.local/state/caelestia-shell/lyrics_jwt
  ~/.local/share/ytm-rs/lyrics_jwt
and prints "OK <len>". Exit code != 0 on failure.
"""
import asyncio
import glob
import json
import os
import sys
import tempfile

CHALLENGE_URL = "https://lyrics.api.dacubeking.com/challenge"
VERIFY_URL = "https://lyrics.api.dacubeking.com/verify-turnstile"
SITEKEY = "0x4AAAAAAB3r6jRoddwH5ypO"

STATE = os.path.expanduser("~/.local/state/caelestia-shell/lyrics_jwt")
YTM = os.path.expanduser("~/.local/share/ytm-rs/lyrics_jwt")
PROFILE = os.path.expanduser("~/.cache/caelestia/better-lyrics-auth")


def _setup_paths():
    for p in (
        os.path.expanduser("~/.local/lib"),
        os.path.expanduser("~/tokenrouter-keys/lib"),
        "/usr/local/lib",
    ):
        if os.path.isdir(os.path.join(p, "ezsolver")) or os.path.isfile(os.path.join(p, "solver.py")):
            if p not in sys.path:
                sys.path.insert(0, p)
    if not os.environ.get("CHROME_PATH"):
        hits = sorted(glob.glob(os.path.expanduser(
            "~/.cache/ms-playwright/chromium-*/chrome-linux*/chrome")))
        if hits:
            os.environ["CHROME_PATH"] = hits[-1]


def _import_solver():
    _setup_paths()
    try:
        import ezsolver.solver as solver  # tokenrouter-keys/lib/ezsolver
        return solver
    except Exception:
        pass
    try:
        import solver as solver  # ~/.local/lib/EzSolver/solver.py
        return solver
    except Exception:
        pass
    for base in (os.path.expanduser("~/.local/lib/EzSolver"),
                 os.path.expanduser("~/tokenrouter-keys/lib/ezsolver")):
        if os.path.isdir(base) and base not in sys.path:
            sys.path.insert(0, base)
    import solver as solver
    return solver


def _write(path, text):
    os.makedirs(os.path.dirname(path), exist_ok=True)
    fd, tmp = tempfile.mkstemp(dir=os.path.dirname(path), prefix=".jwt-")
    with os.fdopen(fd, "w") as f:
        f.write(text)
    os.replace(tmp, path)


async def mint():
    solver = _import_solver()
    os.makedirs(PROFILE, exist_ok=True)
    browser = await solver.start_browser(profile_dir=PROFILE, extra_args=["--window-size=600,700"])
    try:
        page = await browser.get(CHALLENGE_URL)
        token = await solver.solve_on_page(page, SITEKEY, CHALLENGE_URL, timeout=60)
        if not token:
            raise RuntimeError("no turnstile token")
        js = (
            "fetch(" + json.dumps(VERIFY_URL) + ", {"
            "method:'POST', headers:{'Content-Type':'application/json'},"
            "body: JSON.stringify({token: " + json.dumps(token) + "}), credentials:'include'"
            "}).then(function(r){return r.text().then(function(b){return JSON.stringify({status:r.status, body:b});});})"
        )
        res = await page.evaluate(js, await_promise=True)
        if hasattr(res, "value"):
            res = res.value
        data = json.loads(res) if isinstance(res, str) else res
        if int(data.get("status", 0)) != 200:
            raise RuntimeError("verify-turnstile HTTP %s" % data.get("status"))
        jwt = json.loads(data["body"]).get("jwt")
        if not jwt:
            raise RuntimeError("verify-turnstile returned no jwt")
        return jwt
    finally:
        try:
            browser.stop()
        except Exception:
            pass


def main():
    try:
        jwt = asyncio.run(mint())
    except Exception as e:
        print("ERR %s: %s" % (type(e).__name__, e), flush=True)
        return 1
    _write(STATE, jwt)
    try:
        _write(YTM, jwt)
    except OSError:
        pass
    print("OK %d" % len(jwt), flush=True)
    return 0


if __name__ == "__main__":
    sys.exit(main())
