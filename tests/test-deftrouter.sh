#!/bin/sh
set -eu

repo=$(CDPATH= cd -- "$(dirname "$0")/.." && pwd)
test_dir=$(mktemp -d)
trap 'rm -rf "$test_dir"' EXIT HUP INT TERM
mkdir -p "$test_dir/bin"

cat > "$test_dir/bin/curl" <<'STUB'
#!/bin/sh
set -eu
echo call >> "$calls"
case "$*" in *fixture*) exit 99 ;; esac
for arg in "$@"; do
    case "$arg" in @*) headers=${arg#@} ;; esac
done
test "$arg" = https://api.deftrouter.com/v1/balance
test "$(stat -c %a "$headers")" = 600
grep -Fqx 'Authorization: Bearer fixture' "$headers"
printf '%s\n%s\n' "$body" "$code"
STUB
chmod +x "$test_dir/bin/curl"

export PATH="$test_dir/bin:$PATH" calls="$test_dir/calls"
export AIQ_CLAUDE_ENABLED=0 AIQ_CODEX_ENABLED=0 AIQ_COPILOT_ENABLED=0 AIQ_OPENCODE_ENABLED=0
export AIQ_DEEPSEEK_ENABLED=0 AIQ_OPENROUTER_ENABLED=0 AIQ_MISTRAL_ENABLED=0 AIQ_GROK_ENABLED=0
export AIQ_ANTIGRAVITY_ENABLED=0 AIQ_ZAI_ENABLED=0 AIQ_KIMI_ENABLED=0 AIQ_CACHE_TTL=0
export DEFTROUTER_API_KEY=fixture CACHE_FILE="$test_dir/usage.json"
unset AIQ_DEFTROUTER_ENABLED AIQ_VAULT_DEFTROUTER

run_fetch() {
    body="$1" code="${2:-200}" sh "$repo/fetch-usage.sh"
}

run_fetch '{}' | jq -e '.deftrouter.status == "unavailable"' >/dev/null
export AIQ_DEFTROUTER_ENABLED=1
DEFTROUTER_API_KEY= run_fetch '{}' | jq -e '.deftrouter.reason == "not_authenticated"' >/dev/null
test ! -f "$calls"

# The key has a lower spending limit than the wallet. Reservations are already deducted.
run_fetch '{"object":"balance","available_credits":12.5,"wallet_credits":50,"key_remaining_credits":12.5,"key_used_credits":2}' |
    jq -e '.deftrouter.status == "ok" and .deftrouter.balances == [{"currency":"Credits","total":"12.5"}]' >/dev/null
run_fetch '{}' 429 | jq -e '.deftrouter.stale and .deftrouter.balances[0].total == "12.5"' >/dev/null
run_fetch '{"object":"balance","available_credits":0,"key_unlimited":true}' |
    jq -e '.deftrouter.status == "ok" and .deftrouter.balances[0].total == "0"' >/dev/null
run_fetch '{}' 401 | jq -e '.deftrouter.reason == "auth_expired"' >/dev/null
run_fetch '{}' 403 | jq -e '.deftrouter.reason == "access_denied"' >/dev/null
run_fetch '{}' 000 | jq -e '.deftrouter.reason == "network"' >/dev/null
run_fetch '{}' 429 | jq -e '.deftrouter.reason == "rate_limited"' >/dev/null
run_fetch '{"object":"balance","wallet_credits":50}' | jq -e '.deftrouter.status == "error"' >/dev/null
run_fetch '{"object":"balance","available_credits":"unknown"}' | jq -e '.deftrouter.status == "error"' >/dev/null
