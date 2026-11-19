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

## Giving the broker a Claude credential

The broker never reads the macOS keychain. Claude Code's own login stays
where it is. Provide one of these in the environment that starts the
broker:

- an API key: `export ANTHROPIC_API_KEY=sk-ant-...`;
- a long-lived subscription token: run `claude setup-token` on the host,
  then `export CLAUDE_CODE_OAUTH_TOKEN=...`.

Then restart the broker: `kill $(cat build/broker.pid)`. The next
`scripts/agent.sh` starts it again.

## Errors an agent may see

- **401** `missing or unknown capability token`: the run's token isn't in
  `build/broker.tokens`.
- **403** `client outside the agents' subnet`: the request didn't come from
  the vmnet network.
- **404** `unknown route`: the base URL lacks `/anthropic`, `/chatgpt`,
  `/openai` or `/xai`.
- **503** `the host has no credential for X`: see the table above.
- **502** `upstream unreachable`: the host has no network.

Logs (`build/broker.log`) record method, route, status, bytes and time,
never tokens or secrets.
