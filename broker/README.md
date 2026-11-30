# auth-broker

Lends the host's model credentials to agents in unikernels. Nothing secret
ever enters a unikernel.

- Each run gets a random capability token (`mat_...`), written into the
  agent's config inside the rootfs and appended to `build/broker.tokens`.
- The agent calls `http://broker.internal:18790/<route>/...`. The broker
  checks the token, strips it, adds the host's credential for that route,
  and streams the request upstream over TLS.
- The unikernel can reach only the broker (plus a workspace backend, when
  one is given). Two layers enforce that: `solo5-vmnet --allow` on the host
  and the unikernel's own `--allow`. `solo5-vmnet --no-dns` also closes the
  gateway's DNS resolver; other VMs are unreachable because the allow-list
  holds only gateway ports. So a leaked token is
  useless anywhere else, and it stops working once it's removed from the
  tokens file.

| route | upstream | host credential, read per request |
|---|---|---|
| `/anthropic` | api.anthropic.com | `$ANTHROPIC_API_KEY`, or `$CLAUDE_CODE_OAUTH_TOKEN` / `$ANTHROPIC_AUTH_TOKEN` (sent as a Bearer token with the OAuth beta flag) |
| `/deepseek` | api.deepseek.com/anthropic | `$DEEPSEEK_API_KEY` or `build/secrets/deepseek-api.key` (Bearer token) |
| `/chatgpt` | chatgpt.com/backend-api | `~/.codex/auth.json` (`codex login`): access token and account id |
| `/openai` | api.openai.com | `$OPENAI_API_KEY` |
| `/xai` | api.x.ai | `$XAI_API_KEY` |
| `/grok` | cli-chat-proxy.grok.com | `~/.grok/auth.json` (`grok login` on the host); when the key has lapsed the broker runs `grok models` once to refresh it |
| `/meta` | api.meta.ai | `$META_API_KEY` or `build/secrets/meta-api.key` (a Meta Model API key) |

Secrets that the broker keeps itself live in `build/secrets/` (mode 700,
files 600, gitignored). An environment variable with the same meaning
always wins.

## One route per run

`scripts/agent.sh` writes each run's token as `mat_... ROUTE`, bound to
the one route its agent needs: `anthropic` or `deepseek` (claude), `chatgpt` (codex),
`grok` (grok), `meta` (muse), and the configured provider for pi, opencode
and prime. The broker refuses that token on any other route (403), and a
path naming no route goes to the bound one (Muse needs that: it keeps only
the host part of its base URL). A `sh` run's token is bound to `none` and
reaches nothing; its VM doesn't even have the broker on its allow-list. A
bare `mat_...` line, from an older launcher, may still use every route.

## No web access through the provider

Providers can fetch from the internet for the model: hosted web search and
web fetch, remote MCP servers, live search. That would reach the internet
around the unikernel's allow-list, so the broker removes them from every
JSON request body before it goes upstream:

- tools whose `type` starts with `web_search`, `web_fetch`, `x_search`,
  `url_context` or `google_search`, or is `mcp`;
- tools named `web_search`, `web_fetch`, `WebSearch`, `WebFetch`,
  `x_search`, `fetch_url`, `browse` or `browser`;
- the top-level keys `mcp_servers`, `search_parameters` and
  `web_search_options`.

Each removal is logged (`removed web access (...)`). A request that forces
one of them through `tool_choice` is refused. gzip, deflate and zstd bodies
are decompressed to be checked and sent on uncompressed; any other
encoding is refused. The agents' own configs turn their web tools off too
(scripts/agent.sh), so normally there is nothing to remove.

## Giving the broker its own logins

The broker never reads the macOS keychain, so Claude Code's host login
stays where it is. `scripts/broker-login.py` gets the broker a credential
of its own and never prints it:

- `scripts/broker-login.py claude` runs `claude setup-token` (approve in
  the browser it opens) and saves the token to
  `build/secrets/anthropic-oauth.token`. `$ANTHROPIC_API_KEY` or
  `$CLAUDE_CODE_OAUTH_TOKEN` work too. A setup token can't report which
  Claude plan it belongs to (it lacks the `user:profile` scope), so a guest's
  Claude Code shows "API Usage Billing". Set `KYKEON_CLAUDE_PLAN` (`max`,
  `pro`, `ultra`, ...) where `scripts/agent.sh` runs to name the plan: the
  guest then gets a Claude login holding its run's broker token (never the
  real one), shows "Claude Ultra" (say), and keeps Opus as its default model.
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
- **403** `this run's token is for /X only`: the request named a route
  other than the one the token is bound to.
- **403** `this run's token reaches no model route`: a `sh` run's token.
- **403** `web access is disabled here`: the request forced a web tool.
- **404** `unknown route`: the base URL lacks a known route, and the token
  names none (an unbound token). The message lists the routes.
- **415**: a compressed body in an encoding other than gzip, deflate or
  zstd.
- **503** `the host has no credential for X`: see the table above.
- **502** `upstream unreachable`: the host has no network.

Logs (`build/broker.log`) record method, route, status, bytes and time,
never tokens or secrets.
