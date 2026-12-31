# dms-ai-quotas

Monitor Claude, Codex, GitHub Copilot, OpenCode Go, Z.ai, Kimi Code, DeepSeek, OpenRouter, Mistral, Grok, and Antigravity usage limits and balances in your [Dux Modular Shell](https://github.com/duxlabs-dev/dux-shell) (DMS, formerly DankMaterialShell) bar.

<p align="center">
  <img src="assets/screenshot.png" alt="AI Quotas bar pill and popout" width="560"/>
</p>

## Supported providers

| Provider | Data shown | Credentials |
|----------|------------|-------------|
| **Claude** | 5-hour, weekly, and model-scoped weekly usage | Local Claude Code login |
| **Codex** | 5-hour, weekly, and code review usage | Local Codex login (`codex login`) |
| **GitHub Copilot** | Premium request, chat, and completions quota snapshots | `gh auth login`, or `COPILOT_GITHUB_TOKEN` |
| **OpenCode Go** | Rolling (5h), weekly, and monthly usage | `opencode /connect`, or an API key |
| **Z.ai Coding Plan** | 5-hour, weekly, and monthly MCP tool usage | API key |
| **Kimi Code** | 5-hour, weekly, and monthly usage | API key, or the `kimi` login |
| **DeepSeek API** | Balance, API availability, grants, and top-ups | API key |
| **OpenRouter** | Remaining, purchased, and used credits | API key |
| **Mistral** | Monthly API and Vibe Code budgets | API key, or Mistral Vibe login |
| **Grok** | Weekly usage or on-demand spending cap | Local Grok login (`grok login`) |
| **Antigravity** | Usage per model group | `agy` or T3 Code sign-in |

## Features

- One bar pill with a logo and a value for each pinned limit or balance.
- A popout with one tab per provider. The popout widens until every tab fits.
- Pin any limit or balance from the popout. You can pin several per provider.
- When a provider has no window that matches its pins, the pill shows its first window. For example, Codex free plans have no 5-hour window.
- When a blocking limit is used up, the pill shows the provider as used up, even if the pinned window still has room.
- Show remaining or used percentages, in the pill and the popout.
- Reset times as a date or as a countdown.
- Turn each provider on or off.
- Refresh every 30 to 300 seconds. All providers are fetched in parallel.

## Requirements

- DMS 2.0.0 or newer. For DankMaterialShell 1.x, clone the `v1.11.1` tag of AI Quotas: `git clone --branch v1.11.1 https://github.com/agneswd/dms-ai-quotas ~/.config/DankMaterialShell/plugins/aiQuotas`.
- `curl` and `jq`
- Optional: `sqlite3`, to read the newest OpenCode Go key from `opencode.db`
- Optional: `secret-tool` from libsecret, to read the `agy` sign-in for Antigravity and the Mistral Vibe key
- Optional: GitHub CLI (`gh`), to read a GitHub token for Copilot

## Install

```sh
git clone https://github.com/agneswd/dms-ai-quotas \
          ~/.config/dms/plugins/aiQuotas
```

Then in DMS:

1. Open **Settings - Plugins**.
2. Click **Scan**.
3. Enable **AI Quotas**.
4. Add the widget to the bar in **Settings - Bar widgets**.
5. Restart the shell with `dms restart`.

## Settings

| Setting | Default | Description |
|---------|---------|-------------|
| Provider toggles | on | Show or hide each provider |
| Refresh Interval | 60 s | How often to fetch data (30-300 s). Opening the popout also fetches, at most once every 20 s |
| Show Reset Times | on | Show reset information in the popout |
| Show Reset Countdown | off | Show a countdown instead of the reset date and time |
| Display Mode | Remaining (%) | Show remaining or used percentages |
| Hide Unused Pins | off | Leave a pinned limit out of the bar while it is at 0% used |
| OpenCode Go API Key | empty | Optional. Overrides the key from `opencode /connect` |
| Z.ai Coding Plan API Key | empty | Your GLM Coding Plan API key |
| Z.ai Region | Global | Global (`api.z.ai`) or China (`open.bigmodel.cn`) |
| Kimi Code API Key | empty | Recommended. See [Kimi Code](#kimi-code) |
| DeepSeek API Key | empty | From [platform.deepseek.com/api_keys](https://platform.deepseek.com/api_keys) |
| OpenRouter API Key | empty | From [openrouter.ai/settings/keys](https://openrouter.ai/settings/keys) |
| Mistral API Key | empty | From [admin.mistral.ai](https://admin.mistral.ai), or empty for Mistral Vibe |

Use the pin button next to a limit in the popout to choose what the bar pill shows. If the pill has nothing to show, it shows a small robot icon.

## Credentials

The plugin reads credentials from the plugin settings, from local CLI logins, and, when you ask for it, from the freedesktop keyring. It never writes a CLI login, and it renews only the T3 Code Antigravity sign-in, in memory. It passes credentials to `curl` in private header files under a temporary directory, never as process arguments, and it does not write them to the cache.

A setting left empty does not override the environment, so a key exported by a launcher or a service keeps working.

### Claude

Sign in once with `claude`. The plugin then reads the usage data that Claude Code keeps in `~/.claude.json`. Every Claude Code session writes it, also SDK and IDE sessions. The plugin checks it every 15 seconds.

The plugin asks the Claude usage API only when this data is likely out of date:

- One minute after you use Claude Code, if Claude Code did not refresh the data.
- Every 15 minutes, to see usage from other devices and claude.ai.

Claude Code uses the same API, so the plugin keeps its requests to a minimum. It asks at most once a minute. When a window resets, the plugin shows it as unused without a request.

The API can block requests for up to an hour (HTTP 429). The popout then shows when the block ends and when the data was last updated. If a window resets while the data is stale, the plugin shows its usage as unknown.

For data after each response in interactive sessions, you can also add the capture script as your Claude Code status line in `~/.claude/settings.json`. This needs Claude Code 2.1.220 or newer:

```json
{
  "statusLine": {
    "type": "command",
    "command": "sh ~/.config/dms/plugins/aiQuotas/claude-statusline.sh"
  }
}
```

If you already use a custom status line, merge the two `rate_limits` fields from `claude-statusline.sh` into your script.

### Codex and Grok

Sign in with `codex login` and `grok login`. The plugin reads `CODEX_HOME/auth.json` (default `~/.codex/auth.json`) and `GROK_HOME/auth.json` (default `~/.grok/auth.json`).

Grok Build 2 stores that login as a Cursor session (`cursor::session`). The plugin reads the plan usage from Cursor's dashboard service, the same source as `grok usage`. Older Grok logins still use the xAI billing endpoint.

On each turn, Codex writes its current limits to its session files in `CODEX_HOME/sessions`. The plugin reads the newest one, so Codex usage shows a few seconds after a turn. The plugin asks the Codex usage API at most once a minute, or when a plugin setting changes.

### GitHub Copilot

The plugin reads usage snapshots from GitHub's Copilot account endpoint. It uses `COPILOT_GITHUB_TOKEN` if the DMS environment sets it, and otherwise `gh auth token`. Sign in with `gh auth login`. The plugin does not read `GITHUB_TOKEN`, because that variable often holds a broad token for scripts or CI. Copilot access must be enabled for that GitHub account. The endpoint is an internal API and may change independently of GitHub's stable REST API.

### OpenCode Go

1. Subscribe to Go at [opencode.ai](https://opencode.ai) and copy the API key.
2. In the OpenCode TUI, run `/connect`, choose **OpenCode Go**, and paste the key.

The plugin uses the first key it finds:

1. The **OpenCode Go API Key** setting.
2. The newest `opencode-go` key in `opencode.db`. Newer OpenCode versions save `/connect` keys there. This needs `sqlite3`.
3. The `opencode-go` key in `auth.json`.
4. A keyring entry named by `AIQ_VAULT_OPENCODE`.

Both files are in `OPENCODE_DATA_DIR`, by default `~/.local/share/opencode`.

### Keyring

A key can come from the freedesktop keyring, read at the moment of use, so it never enters the environment. Leave the matching setting empty and give the provider a lookup spec: the attribute/value words `secret-tool lookup` takes. The spec is not a secret, so it can live in any environment file, for example `~/.config/environment.d/90-dms.conf`.

```sh
AIQ_VAULT_ZAI="service zai username quota"
AIQ_VAULT_OPENROUTER="service openrouter username quota"
AIQ_VAULT_OPENCODE="service opencode username quota"
AIQ_VAULT_KIMI="service kimi username quota"
AIQ_VAULT_DEEPSEEK="service deepseek username quota"
AIQ_VAULT_MISTRAL="service mistral username quota"
```

The shell reads the environment when it starts, so restart it after adding a spec. `AIQ_VAULT_TIMEOUT` bounds the lookup in seconds (default 3): a locked keyring raises a prompt and waits, and the fetch continues without a key rather than blocking. The plugin fetches about once a minute, so a locked keyring can show its unlock prompt again on each fetch until you unlock it.

For Kimi Code, a keyring key comes before the `kimi` login token.

### Z.ai Coding Plan

Paste the API key of your GLM Coding Plan into **Z.ai Coding Plan API Key**. Find it at [z.ai/manage-apikey/apikey-list](https://z.ai/manage-apikey/apikey-list). For a BigModel key from open.bigmodel.cn, set **Z.ai Region** to China. The plugin sends the key only to `api.z.ai` or `open.bigmodel.cn`.

### Kimi Code

Paste a Kimi Code API key into **Kimi Code API Key**. Find it in the [Kimi Code console](https://www.kimi.com/code/console). This is the recommended setup.

Without a key, the plugin uses the login token of the `kimi` CLI from `~/.kimi-code/credentials/kimi-code.json`. That token expires about 15 minutes after `kimi` stops, and only `kimi` refreshes it. The plugin then shows that the login expired until you run `kimi` again.

The plugin sends the key to `api.kimi.com`. To use `api.kimi.ai`, set `KIMI_CODE_BASE_URL=https://api.kimi.ai/coding/v1` in the environment of DMS.

### Mistral

Paste a Mistral API key from [admin.mistral.ai](https://admin.mistral.ai) into **Mistral API Key**, or configure `AIQ_VAULT_MISTRAL`.

Without a configured key, if `VIBE_HOME` (default `~/.vibe`) exists, the plugin reads `MISTRAL_API_KEY` from `~/.vibe/.env` or from Mistral Vibe's freedesktop keyring entry (`ai.mistral.vibe`). The key is sent only to `api.mistral.ai` to read `/v1/billing/budget` and `/v1/billing/subscription`, and needs organization usage permission (`see_org_inference_usage`).

### Antigravity

Sign in with the Antigravity CLI (`agy`) or with Antigravity in T3 Code. No other setup is necessary.

The plugin asks Google's `retrieveUserQuotaSummary` endpoint on `daily-cloudcode-pa.googleapis.com` and `cloudcode-pa.googleapis.com`, at most once a minute. The daily host meters personal accounts, so its value wins when both hosts report a bucket. Google answers only `agy`, so the request sends the `agy` User-Agent, as T3 Code does.

Most accounts have a 5-hour and a weekly limit per model group. For some accounts, Google returns one value per model and effort level, without a window. The plugin then shows one limit per model family, such as Gemini Flash, with the most used value.

The access token comes from one of these sources:

1. The `agy` keyring entry (`gemini` / `antigravity-unified`, or `gemini` / `antigravity` before `agy` 1.5.30), read with `secret-tool`. Only `agy` renews this token, so it expires one hour after `agy` last ran.
2. A T3 Code Antigravity sign-in in `~/.t3/userdata/providers/antigravity/*/antigravity-acp/acp_token.json`. This file has its own OAuth client, so the plugin renews a token from it. The renewed token stays in memory.

Without a usable token, the plugin can read the snapshot that `antigravity-statusline.sh` saves on each `agy` turn. To use it, set the script as the `agy` status line command in `~/.gemini/antigravity-cli/settings.json`:

```json
{
  "statusLine": {
    "type": "command",
    "command": "sh ~/.config/dms/plugins/aiQuotas/antigravity-statusline.sh",
    "stack_with_default": true
  }
}
```

When the snapshot and the API both have data, the newer one wins. A snapshot older than one hour is marked as stale.

## How it works

`AiQuotasDaemon.qml` runs `fetch-usage.sh` on each refresh. The script runs one module per enabled provider from `providers/` in parallel. It merges the results into one JSON line, caches it in `$XDG_CACHE_HOME/dms-ai-quotas/usage.json` until 5 seconds before the next refresh, and prints it. When the popout opens, the daemon fetches again without the cache, at most once every 20 seconds; Claude, Codex, and Antigravity still limit their own API calls. Every 15 seconds, the daemon also refreshes Claude, Codex, and Antigravity with `AIQ_PROVIDERS`. These modules read local data first and limit their own API calls. `AiQuotasWidget.qml` shows the result in the bar pill and the popout.

When a request fails for a temporary reason (no network, HTTP 429 or 5xx, or an answer that cannot be read), the plugin keeps the last good result for up to one day. The popout shows when that result was captured. Login and access errors always show.

```
providers/claude.sh       Claude Code usage cache and status line, api.anthropic.com when stale
providers/codex.sh        Codex session files, chatgpt.com/backend-api/wham/usage at most once a minute
providers/copilot.sh     api.github.com/copilot_internal/user
providers/opencode.sh     opencode.ai/zen/go/v1/usage
providers/zai.sh          api.z.ai/api/monitor/usage/quota/limit
providers/kimi.sh         api.kimi.com/coding/v1/usages
providers/deepseek.sh     api.deepseek.com/user/balance
providers/openrouter.sh   openrouter.ai/api/v1/credits
providers/mistral.sh      api.mistral.ai/v1/billing/budget and /v1/billing/subscription
providers/grok.sh         api2.cursor.sh DashboardService for Grok Build 2, cli-chat-proxy.grok.com/v1/billing for older logins
providers/antigravity.sh  daily-cloudcode-pa and cloudcode-pa retrieveUserQuotaSummary, agy statusLine snapshot
```

To add a provider:

1. Add `providers/<id>.sh` with a `fetch_<id>` function. `providers/lib.sh` describes the output.
2. Add the id to `providers` in `fetch-usage.sh`.
3. Add an entry to `providers` in `AiQuotasWidget.qml` and `assets/<id>-logo.svg`.
4. Add the toggle and any key to `AiQuotasSettings.qml` and to the maps in `AiQuotasDaemon.qml`.

## Development

Run the fetch tests. They use a fake `curl` and fixture credentials:

```sh
for test in tests/test-*.sh; do sh "$test" || echo "FAILED: $test"; done
```

Render the plugin with the real DMS components and the demo data in `tests/fixtures/demo-usage.json`. This needs DMS 2.x, `qs`, and `xvfb-run`. The render uses a virtual X server, its own D-Bus session, and temporary XDG directories, so it does not change the running shell. It fails if the plugin uses a component that DMS marks as deprecated. It saves the images to `tests/render-output`:

```sh
sh tests/render.sh
```

To refresh the README screenshot:

```sh
AIQ_RENDER_SCALE=2 AIQ_UPDATE_SCREENSHOT=1 sh tests/render.sh
```

## License

MIT

The settings UI uses selected components from [dms-common](https://github.com/hthienloc/dms-common) by Loc Huynh.
