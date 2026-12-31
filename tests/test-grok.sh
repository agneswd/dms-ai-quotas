#!/bin/sh
set -eu

repo=$(CDPATH= cd -- "$(dirname "$0")/.." && pwd)
test_dir=$(mktemp -d)
trap 'rm -rf "$test_dir"' EXIT HUP INT TERM
mkdir -p "$test_dir/bin" "$test_dir/grok"
printf '%s\n' '{"account":{"key":"test","email":"test@example.com"}}' > "$test_dir/grok/auth.json"

cat > "$test_dir/bin/curl" <<'EOF'
#!/bin/sh
for arg in "$@"; do
    case "$arg" in
        *GetCurrentPeriodUsage*)
            printf '%s\n200\n' "$GROK_USAGE_RESPONSE"
            exit 0
            ;;
        *GetPlanInfo*)
            printf '%s\n200\n' "$GROK_PLAN_RESPONSE"
            exit 0
            ;;
        *cli-chat-proxy.grok.com*)
            if [ "${GROK_REJECT_LEGACY:-0}" = "1" ]; then
                printf '%s\n401\n' '{"error":"legacy billing rejected"}'
                exit 0
            fi
            printf '%s\n200\n' "$GROK_RESPONSE"
            exit 0
            ;;
    esac
done
printf '%s\n200\n' "${GROK_RESPONSE:-}"
EOF
chmod +x "$test_dir/bin/curl"

run_grok_fetch() {
    env PATH="$test_dir/bin:$PATH" \
        AIQ_CLAUDE_ENABLED=0 \
        AIQ_CODEX_ENABLED=0 \
        AIQ_COPILOT_ENABLED=0 \
        AIQ_OPENCODE_ENABLED=0 \
        AIQ_DEEPSEEK_ENABLED=0 \
        AIQ_OPENROUTER_ENABLED=0 \
        AIQ_MISTRAL_ENABLED=0 \
        AIQ_GROK_ENABLED=1 \
        AIQ_ANTIGRAVITY_ENABLED=0 AIQ_ZAI_ENABLED=0 AIQ_KIMI_ENABLED=0 \
        AIQ_CACHE_TTL=0 \
        GROK_HOME="$test_dir/grok" \
        CACHE_FILE="$test_dir/usage.json" \
        "$@" \
        sh "$repo/fetch-usage.sh"
}

run_grok_fetch \
    GROK_RESPONSE='{"config":{"currentPeriod":{"end":"2030-01-01T00:00:00Z"},"isUnifiedBillingUser":true,"onDemandCap":{"val":100},"onDemandUsed":{"val":25}}}' \
    | jq -e \
        '.grok.status == "ok"
         and .grok.entries == [{"name":"Billing","kind":"on_demand","percentUsed":25,"resetAt":1893456000}]' \
        >/dev/null

run_grok_fetch \
    GROK_RESPONSE='{"config":{"currentPeriod":{"type":"USAGE_PERIOD_TYPE_WEEKLY","end":"2030-01-01T00:00:00Z"},"isUnifiedBillingUser":true,"onDemandCap":{"val":0},"onDemandUsed":{"val":0}}}' \
    | jq -e \
        '.grok.status == "ok"
         and .grok.entries == [{"name":"Billing","kind":"plan","percentUsed":0,"resetAt":1893456000}]' \
        >/dev/null

run_grok_fetch \
    GROK_RESPONSE='{"config":{"onDemandCap":{"val":0},"onDemandUsed":{"val":0}}}' \
    | jq -e \
        '.grok.status == "unavailable"
         and .grok.reason == "no_quota"
         and (.grok.error | not)' \
        >/dev/null

# Grok Build 2 keeps a Cursor session beside a stale xAI row. The Cursor
# session is the live login, and the old billing proxy must not be called.
printf '%s\n' '{
  "cursor::session":{"key":"cursor-session","expires_at":"2030-01-01T00:00:00Z"},
  "https://auth.x.ai::old":{"key":"expired-xai","email":"test@example.com","expires_at":"2020-01-01T00:00:00Z"}
}' > "$test_dir/grok/auth.json"

run_grok_fetch \
    GROK_REJECT_LEGACY=1 \
    GROK_USAGE_RESPONSE='{"billingCycleEnd":"1893456000000","planUsage":{"totalPercentUsed":5.8}}' \
    GROK_PLAN_RESPONSE='{"planInfo":{"planName":"Super","includedUsagePeriod":"INCLUDED_USAGE_PERIOD_WEEKLY","includedUsageResetsAt":"1893456000000"}}' \
    | jq -e \
        '.grok.status == "ok"
         and .grok.plan == "Super"
         and .grok.email == "test@example.com"
         and .grok.entries == [{"name":"Billing","kind":"plan","period":"weekly","percentUsed":5.8,"resetAt":1893456000}]' \
        >/dev/null

run_grok_fetch \
    GROK_REJECT_LEGACY=1 \
    GROK_USAGE_RESPONSE='{"billingCycleEnd":"1893456000000","planUsage":{"includedSpend":25,"limit":100}}' \
    GROK_PLAN_RESPONSE='{"planInfo":{"planName":"Pro","includedUsagePeriod":"INCLUDED_USAGE_PERIOD_MONTHLY","billingCycleEnd":"1893456000000"}}' \
    | jq -e \
        '.grok.status == "ok"
         and .grok.plan == "Pro"
         and .grok.entries == [{"name":"Billing","kind":"plan","period":"monthly","percentUsed":25,"resetAt":1893456000}]' \
        >/dev/null
