# auth-broker

Lends the host's model credentials to agents in unikernels. Nothing secret
ever enters a unikernel.

- Each run gets a random capability token (`mat_...`), written into the
  agent's config inside the rootfs and appended to `build/broker.tokens`.
- The agent calls `http://broker.internal:18790/<route>/...`. The broker
  checks the token, strips it, adds the host's credential for that route,
  and streams the request upstream over TLS.
- The unikernel can reach only the broker. Two layers enforce that:
  `solo5-vmnet --allow` on the host and the unikernel's own `--allow`. So a
  leaked token is useless anywhere else, and it stops working once it's
  removed from the tokens file.

| route | upstream | host credential, read per request |
|---|---|---|
| `/anthropic` | api.anthropic.com | `$ANTHROPIC_API_KEY`, or `$CLAUDE_CODE_OAUTH_TOKEN` / `$ANTHROPIC_AUTH_TOKEN` (sent as a Bearer token with the OAuth beta flag) |
| `/chatgpt` | chatgpt.com/backend-api | `~/.codex/auth.json` (`codex login`): access token and account id |
| `/openai` | api.openai.com | `$OPENAI_API_KEY` |
| `/xai` | api.x.ai | `$XAI_API_KEY` |
| `/grok` | cli-chat-proxy.grok.com | `~/.grok/auth.json` (`grok login` on the host); when the key has lapsed the broker runs `grok models` once to refresh it |
| `/meta` | api.meta.ai | `$META_API_KEY` or `build/secrets/meta-api.key` (a Meta Model API key) |

Secrets that the broker keeps itself live in `build/secrets/` (mode 700,
files 600, gitignored). An environment variable with the same meaning
always wins. A token line in `build/broker.tokens` can name a default
route (`mat_... meta`). Muse needs one, because it keeps only the host
part of its base URL.

## Giving the broker its own logins

The broker never reads the macOS keychain, so Claude Code's host login
stays where it is. `scripts/broker-login.py` gets the broker a credential
of its own and never prints it:

- `scripts/broker-login.py claude` runs `claude setup-token` (approve in
  the browser it opens) and saves the token to
  `build/secrets/anthropic-oauth.token`. `$ANTHROPIC_API_KEY` or
  `$CLAUDE_CODE_OAUTH_TOKEN` work too.
- `scripts/broker-login.py meta` runs Meta's device sign-in (open the link,
  confirm the code) and saves `build/secrets/meta-oauth.json`. **Muse's API
  refuses a sign-in token**: it wants a Model API key, which the sign-in
  can mint (Muse's own launcher does: `POST https://api.meta.ai/muse-code/key`).
  The broker never mints keys by itself, because each one is a key on the
  person's Meta account; minting is their decision. With their go-ahead,
  POST `{}` to that URL with `Authorization: Bearer <access_token from
  meta-oauth.json>` and write the response's `api_key` to
  `build/secrets/meta-api.key` (mode 600). Revoke keys at
  https://dev.meta.ai.
- `scripts/broker-login.py status` lists which providers have a credential.

The broker reads credentials per request, so a new one needs no restart.
To restart it anyway: `kill $(cat build/broker.pid)`. The next
`scripts/agent.sh` starts it again.

## Errors an agent may see

- **401** `missing or unknown capability token`: the run's token isn't in
  `build/broker.tokens`.
- **403** `client outside the agents' subnet`: the request didn't come from
  the vmnet network.
- **404** `unknown route`: the base URL lacks a known route, and the token
  names no default. The message lists the routes.
- **503** `the host has no credential for X`: see the table above.
- **502** `upstream unreachable`: the host has no network.

Logs (`build/broker.log`) record method, route, status, bytes and time,
never tokens or secrets.
