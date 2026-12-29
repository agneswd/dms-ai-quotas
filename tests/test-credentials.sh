#!/bin/sh
set -eu

# Exercise every provider with fixture credentials before changing transport.
# Failures: secrets in arguments, incorrect headers, public temp files, stale
# credential files, and missing credentials after a provider changes transport.
repo=$(CDPATH= cd -- "$(dirname "$0")/.." && pwd)
test_dir=$(mktemp -d)
trap 'rm -rf "$test_dir"' EXIT HUP INT TERM
mkdir -p "$test_dir/bin" "$test_dir/claude" "$test_dir/codex" "$test_dir/grok" "$test_dir/tmp"
printf '%s\n' '{"claudeAiOauth":{"accessToken":"fixture-secret-claude"}}' > "$test_dir/claude/.credentials.json"
printf '%s\n' '{"tokens":{"access_token":"fixture-secret-codex","account_id":"fixture-account"}}' > "$test_dir/codex/auth.json"
printf '%s\n' '{"account":{"key":"fixture-secret-grok"}}' > "$test_dir/grok/auth.json"

cat > "$test_dir/bin/curl" <<'EOF'
#!/bin/sh
set -eu
printf '%s\n' "$@" >> "$AIQ_TEST_REQUESTS"
if printf '%s\n' "$@" | grep -Eq 'fixture-secret-|fixture-account'; then
    exit 99
fi
header_file=""
for arg in "$@"; do
    case "$arg" in
        @*) header_file=${arg#@} ;;
    esac
done
test -n "$header_file"
test "$(stat -c %a "$header_file")" = 600
for arg in "$@"; do
    case "$arg" in
        *api.anthropic.com*) provider=claude; body='{"five_hour":{"utilization":10}}' ;;
        *chatgpt.com*) provider=codex; body='{"plan_type":"plus","rate_limit":{"primary_window":{"used_percent":10,"reset_at":1893456000}}}'; grep -Fq 'ChatGPT-Account-Id: fixture-account' "$header_file" ;;
        *api.github.com/copilot_internal/user*) provider=copilot; body='{"quota_snapshots":{"premium_interactions":{"percent_remaining":90}}}' ;;
        *opencode.ai*) provider=opencode; body='{"usage":{"rolling":{"percent":10}}}' ;;
        *api.deepseek.com*) provider=deepseek; body='{"is_available":true,"balance_infos":[{"currency":"USD","total_balance":"10","granted_balance":"0","topped_up_balance":"10"}]}' ;;
        *api.kimi.com*) provider=kimi; body='{"usages":{"limit_5h":{"used_ratio":0.1}}}' ;;
        *api.z.ai*) provider=zai; body='{"code":200,"success":true,"data":{"limits":[{"type":"TOKENS_LIMIT","unit":3,"number":5,"percentage":10}]}}' ;;
        *openrouter.ai*) provider=openrouter; body='{"data":{"total_credits":20,"total_usage":10}}' ;;
        https://api.deftrouter.com/v1/balance) provider=deftrouter; body='{"object":"balance","available_credits":12.5}' ;;
        *api.mistral.ai/v1/billing/budget*) provider=mistral; body='{"api_budget":{"usage_percentage":10,"initial_budget":30,"currency":"EUR","reset_at":"2030-01-01T00:00:00Z"},"vibe_budget":{"usage_percentage":20,"initial_budget":300,"currency":"EUR","reset_at":"2030-01-01T00:00:00Z"}}' ;;
        *api.mistral.ai/v1/billing/subscription*) provider=mistral; body='{"plan_name":"INDIVIDUAL","payg_enabled":false,"vibe_payg_enabled":false,"enterprise":false}' ;;
        *cli-chat-proxy.grok.com*) provider=grok; body='{"config":{"currentPeriod":{"type":"USAGE_PERIOD_TYPE_WEEKLY","end":"2030-01-01T00:00:00Z"},"onDemandCap":{"val":0},"onDemandUsed":{"val":0}}}' ;;
    esac
done
if [ "$provider" = copilot ]; then
    grep -Fqx 'Authorization: token fixture-secret-copilot' "$header_file"
else
    grep -Fqx "Authorization: Bearer fixture-secret-$provider" "$header_file"
fi
printf '%s\n' "$provider" >> "$AIQ_TEST_PROVIDERS"
printf '%s' "$body"
printf '\n200\n'
EOF
chmod +x "$test_dir/bin/curl"

env PATH="$test_dir/bin:$PATH" TMPDIR="$test_dir/tmp" \
    XDG_CACHE_HOME="$test_dir/cache" CLAUDE_CONFIG_DIR="$test_dir/claude" \
    CODEX_HOME="$test_dir/codex" GROK_HOME="$test_dir/grok" \
    AIQ_TEST_REQUESTS="$test_dir/requests.txt" AIQ_TEST_PROVIDERS="$test_dir/providers.txt" \
    AIQ_CLAUDE_ENABLED=1 AIQ_CODEX_ENABLED=1 AIQ_COPILOT_ENABLED=1 AIQ_OPENCODE_ENABLED=1 \
    AIQ_DEEPSEEK_ENABLED=1 AIQ_OPENROUTER_ENABLED=1 AIQ_MISTRAL_ENABLED=1 AIQ_GROK_ENABLED=1 \
    AIQ_DEFTROUTER_ENABLED=1 DEFTROUTER_API_KEY=fixture-secret-deftrouter \
    AIQ_ANTIGRAVITY_ENABLED=0 AIQ_ZAI_ENABLED=1 AIQ_KIMI_ENABLED=1 AIQ_FORCE_REFRESH=1 \
    OPENCODE_GO_API_KEY=fixture-secret-opencode DEEPSEEK_API_KEY=fixture-secret-deepseek \
    OPENROUTER_API_KEY=fixture-secret-openrouter MISTRAL_API_KEY=fixture-secret-mistral ZAI_API_KEY=fixture-secret-zai \
    KIMI_API_KEY=fixture-secret-kimi COPILOT_GITHUB_TOKEN=fixture-secret-copilot \
    sh "$repo/fetch-usage.sh" > "$test_dir/result.json"

jq -e '[.claude,.codex,.copilot,.opencode,.zai,.kimi,.deepseek,.openrouter,.deftrouter,.mistral,.grok] | all(.status == "ok")' "$test_dir/result.json" >/dev/null
test "$(sort -u "$test_dir/providers.txt" | wc -l)" -eq 11
test -z "$(find "$test_dir/tmp" -mindepth 1 -print -quit)"
if grep -rEq 'fixture-secret-|fixture-account' "$test_dir/cache"; then
    printf '%s\n' 'Credentials were written to the cache.' >&2
    exit 1
fi
if [ -n "${AIQ_TEST_ARTIFACT_DIR:-}" ]; then
    mkdir -p "$AIQ_TEST_ARTIFACT_DIR"
    cp "$test_dir/result.json" "$AIQ_TEST_ARTIFACT_DIR/credentials-result.json"
    cp "$test_dir/requests.txt" "$AIQ_TEST_ARTIFACT_DIR/credentials-requests.txt"
fi
printf '%s\n' 'Provider credential transport checks passed.'
