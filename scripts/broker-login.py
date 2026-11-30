#!/usr/bin/env python3
"""broker-login: give the auth broker its own login for a provider.

What this does
  The broker (broker/auth-broker.py) lends credentials to agents in
  unikernels.  Some host logins sit in the macOS keychain, which the broker
  does not read.  This gets the broker a credential of its own, stored under
  build/secrets/ (mode 700, files 600), and never prints a secret.

  claude   runs `claude setup-token` (opens a browser; approve there), then
           saves the long-lived token to build/secrets/anthropic-oauth.token
  meta     Meta's device sign-in, the one Muse's launcher uses: prints a link
           and a code, waits for approval in the browser, then saves the
           OAuth tokens to build/secrets/meta-oauth.json (the broker
           refreshes them)
  status   which providers the broker has a credential for

Usage
  scripts/broker-login.py claude|meta|status [--secrets DIR]

What can block you
  Both logins need a person to approve in a browser.  An agent can start
  this and hand the person the link (meta) or the browser tab (claude).
"""
import argparse
import json
import os
import re
import subprocess
import sys
import tempfile
import time
import urllib.error
import urllib.parse
import urllib.request

HERE = os.path.dirname(os.path.abspath(__file__))
DEFAULT_SECRETS = os.path.normpath(os.path.join(HERE, "..", "build", "secrets"))

# Meta's public device-code client, as in https://api.meta.ai/muse-launcher.sh
META_AUTH = "https://auth.meta.com"
META_CLIENT = "1031625952748946"
META_DEVICE = "/oidc/device/authorization/"
META_TOKEN = "/oidc/device/token/"
UA = "kykeon-broker-login/1"


def secrets_dir(d):
    os.makedirs(d, exist_ok=True)
    os.chmod(d, 0o700)
    return d


def save(path, text):
    fd = os.open(path + ".tmp", os.O_WRONLY | os.O_CREAT | os.O_TRUNC, 0o600)
    with os.fdopen(fd, "w") as f:
        f.write(text)
    os.replace(path + ".tmp", path)


def login_claude(d):
    """claude setup-token under script(1), so it has a terminal; the token is
    taken from the transcript, which is then deleted"""
    raw = tempfile.NamedTemporaryFile(dir=d, prefix=".setup-token.", delete=False)
    raw.close()
    os.chmod(raw.name, 0o600)
    try:
        print("broker-login: running `claude setup-token`; approve in the browser it opens", file=sys.stderr)
        subprocess.run(["script", "-q", raw.name, "claude", "setup-token"], check=False)
        with open(raw.name, "rb") as f:
            text = f.read().decode("utf-8", "replace")
    finally:
        os.unlink(raw.name)
    text = re.sub(r"\x1b\[[0-9;?]*[A-Za-z]|\x1b\][^\x07]*\x07|\x1b[()][A-Z0-9]|\r", "", text)
    toks = sorted({m.replace("\n", "") for m in re.findall(r"sk-ant-oat[A-Za-z0-9_\-]+(?:\n[A-Za-z0-9_\-]+)*", text)}, key=len)
    if not toks:
        sys.exit("broker-login: no token in the setup-token output; run it again and approve in the browser")
    save(os.path.join(d, "anthropic-oauth.token"), toks[-1] + "\n")
    print(f"broker-login: saved a Claude token ({len(toks[-1])} chars) to {d}/anthropic-oauth.token", file=sys.stderr)


def meta_post(endpoint, fields):
    req = urllib.request.Request(META_AUTH + endpoint, data=urllib.parse.urlencode(fields).encode(),
                                 headers={"Accept": "application/json", "User-Agent": UA})
    try:
        with urllib.request.urlopen(req, timeout=30) as r:
            return r.status, json.load(r)
    except urllib.error.HTTPError as e:
        try:
            return e.code, json.load(e)
        except ValueError:
            return e.code, {}


def meta_store(d, tok):
    rec = {"access_token": tok["access_token"], "refresh_token": tok.get("refresh_token"),
           "expires_at": int(time.time()) + int(tok.get("expires_in") or 3600), "obtained_via": "device_code"}
    save(os.path.join(d, "meta-oauth.json"), json.dumps(rec) + "\n")


def login_meta(d):
    st, r = meta_post(META_DEVICE, {"client_id": META_CLIENT})
    if st // 100 != 2 or "device_code" not in r:
        sys.exit(f"broker-login: Meta sign-in could not start (HTTP {st})")
    link = r.get("verification_uri_complete") or r["verification_uri"]
    print(f"\nOpen this page to sign in to Meta:\n  {link}\n"
          f"{'Confirm' if r.get('verification_uri_complete') else 'Enter'} this code:\n  {r['user_code']}\n", file=sys.stderr, flush=True)
    interval = int(r.get("interval") or 5)
    deadline = time.time() + min(1800, max(60, int(r.get("expires_in") or 900)))
    while time.time() < deadline:
        time.sleep(interval)
        st, t = meta_post(META_TOKEN, {"grant_type": "urn:ietf:params:oauth:grant-type:device_code",
                                       "device_code": r["device_code"], "client_id": META_CLIENT})
        if st // 100 == 2 and t.get("access_token"):
            meta_store(d, t)
            print(f"broker-login: signed in; saved {d}/meta-oauth.json", file=sys.stderr)
            return
        err = t.get("error")
        if err == "slow_down":
            interval += 5
        elif err != "authorization_pending":
            sys.exit(f"broker-login: Meta sign-in failed ({err or 'HTTP %d' % st})")
    sys.exit("broker-login: the sign-in link expired before it was approved")


def status(d):
    def has(f):
        return os.path.exists(os.path.join(d, f))
    rows = [
        ("anthropic (claude)", bool(os.environ.get("ANTHROPIC_API_KEY") or os.environ.get("CLAUDE_CODE_OAUTH_TOKEN")) or has("anthropic-oauth.token") or has("anthropic-api.key")),
        ("deepseek (claude)", bool(os.environ.get("DEEPSEEK_API_KEY")) or has("deepseek-api.key")),
        ("chatgpt (codex)", os.path.exists(os.path.expanduser("~/.codex/auth.json"))),
        ("grok (grok build)", os.path.exists(os.path.expanduser("~/.grok/auth.json"))),
        ("meta (muse)", bool(os.environ.get("META_API_KEY")) or has("meta-api.key") or has("meta-oauth.json")),
    ]
    for name, ok in rows:
        print(f"{name:20} {'yes' if ok else 'no'}")


def main():
    ap = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    ap.add_argument("provider", choices=["claude", "meta", "status"])
    ap.add_argument("--secrets", default=DEFAULT_SECRETS)
    a = ap.parse_args()
    d = secrets_dir(a.secrets)
    {"claude": login_claude, "meta": login_meta, "status": status}[a.provider](d)


if __name__ == "__main__":
    main()
