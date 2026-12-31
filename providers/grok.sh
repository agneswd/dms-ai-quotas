# Grok usage from the local grok login (OAuth, not an API key).
#
# Grok Build 2 stores a Cursor session in GROK_HOME/auth.json under
# "cursor::session". That token is not accepted by the old xAI billing proxy.
# Read the same plan usage Grok itself shows:
#   POST https://api2.cursor.sh/aiserver.v1.DashboardService/GetCurrentPeriodUsage
#   POST https://api2.cursor.sh/aiserver.v1.DashboardService/GetPlanInfo
#
# Older Grok logins keep an https://auth.x.ai::* entry, or the legacy
# {"account":{"key","email"}} object. Those still use:
#   GET https://cli-chat-proxy.grok.com/v1/billing?format=credits
#
# Env: GROK_HOME (default ~/.grok)

# Choose the login the current Grok install actually uses. A Cursor session
# wins over a leftover auth.x.ai row, because Grok 2 no longer refreshes that
# row. Sets grok_kind, access_token, email, expires_at, and team_id.
grok_select_auth() {
    grok_kind="" access_token="" email="" expires_at="" team_id=""
    [ -f "$1" ] || return 0
    eval "$(jq -r '
        def usable: type == "object" and ((.key // "") | length) > 0;
        .["cursor::session"] as $cursor |
        ([to_entries[]
            | select(.key | startswith("https://auth.x.ai"))
            | .value
            | select(usable)] | .[0]) as $xai |
        ([to_entries[]
            | select(.key != "cursor::session")
            | select((.key | startswith("https://auth.x.ai")) | not)
            | .value
            | select(usable)] | .[0]) as $legacy |
        (if ($cursor | usable) then
            {kind: "cursor", token: $cursor.key,
             email: ($cursor.email // $xai.email // $legacy.email // ""),
             expires: ($cursor.expires_at // ""),
             team: ($cursor.selected_cursor_team_id // $cursor.team_id // "")}
         elif ($xai | usable) then
            {kind: "xai", token: $xai.key, email: ($xai.email // ""),
             expires: ($xai.expires_at // ""), team: ""}
         elif ($legacy | usable) then
            {kind: "xai", token: $legacy.key, email: ($legacy.email // ""),
             expires: ($legacy.expires_at // ""), team: ""}
         else
            {kind: "", token: "", email: "", expires: "", team: ""}
         end)
        | @sh "grok_kind=\(.kind) access_token=\(.token) email=\(.email) expires_at=\(.expires) team_id=\(.team)"
    ' "$1" 2>/dev/null)"
}

grok_login_expired() {
    [ -n "$expires_at" ] || return 1
    _exp=$(jq -nr --arg t "$expires_at" "$AIQ_JQ_DEFS"' $t | timestamp')
    case "$_exp" in ''|*[!0-9]*) return 1 ;; esac
    [ "$_exp" -gt 0 ] && [ "$_exp" -le "$(date +%s)" ]
}

grok_fetch_cursor() {
    set -- "Authorization: Bearer $access_token" \
        "Content-Type: application/json" \
        "Connect-Protocol-Version: 1" \
        "x-cursor-client-type: cli" \
        "x-cursor-client-app: cli" \
        "x-cursor-app-domain: agent"
    [ -z "$team_id" ] || set -- "$@" "x-cursor-team-id: $team_id"
    headers=$(aiq_headers grok "$@")

    aiq_request "$headers" \
        "https://api2.cursor.sh/aiserver.v1.DashboardService/GetCurrentPeriodUsage" \
        -X POST --data '{}'
    usage_code=$http_code
    usage_body=$http_body

    case "$usage_code" in
        2??) ;;
        401|403) aiq_status error auth_expired "Grok login expired. Run grok login again."; return ;;
        *) aiq_http_failure "$usage_code" "the Grok usage service"; return ;;
    esac

    aiq_request "$headers" \
        "https://api2.cursor.sh/aiserver.v1.DashboardService/GetPlanInfo" \
        -X POST --data '{}'
    plan_body=""
    case "$http_code" in
        2??) plan_body=$http_body ;;
    esac

    parsed=$(jq -cn --arg email "$email" --argjson usage "$usage_body" \
        --argjson plan "${plan_body:-null}" "$AIQ_JQ_DEFS"'
        def period_name:
            if . == 1 or . == "MONTHLY" or . == "INCLUDED_USAGE_PERIOD_MONTHLY" then "monthly"
            elif . == 2 or . == "WEEKLY" or . == "INCLUDED_USAGE_PERIOD_WEEKLY" then "weekly"
            else empty
            end;
        ($usage.planUsage // $usage.plan_usage // {}) as $u |
        ($plan.planInfo // $plan.plan_info // {}) as $p |
        ($u.totalPercentUsed // $u.total_percent_used) as $pct |
        ($u.includedSpend // $u.included_spend) as $spend |
        ($u.limit) as $limit |
        (if $pct != null then ($pct | number)
         elif ($limit | number) > 0 then (100 * ($spend | number) / ($limit | number))
         else null
         end) as $used |
        (($p.includedUsagePeriod // $p.included_usage_period) | period_name) as $period |
        (if $period == "weekly" then
            ($p.includedUsageResetsAt // $p.included_usage_resets_at
             // $usage.billingCycleEnd // $usage.billing_cycle_end)
         else
            ($usage.billingCycleEnd // $usage.billing_cycle_end
             // $p.billingCycleEnd // $p.billing_cycle_end
             // $p.includedUsageResetsAt // $p.included_usage_resets_at)
         end | timestamp) as $reset |
        if $used == null then
            {status: "unavailable", reason: "no_quota"}
        else
            {
                status: "ok",
                plan: ($p.planName // $p.plan_name // "Grok"),
                email: (if $email == "" then null else $email end),
                entries: [{
                    name: "Billing",
                    kind: "plan",
                    period: ($period // "weekly"),
                    percentUsed: ($used | clamp_pct),
                    resetAt: $reset
                }]
            }
        end
    ' 2>/dev/null) || parsed=""
    if [ -n "$parsed" ]; then
        printf '%s\n' "$parsed"
    else
        aiq_status error "" "Could not parse Grok usage response"
    fi
}

grok_fetch_xai() {
    headers=$(aiq_headers grok "Authorization: Bearer $access_token")
    aiq_request "$headers" "https://cli-chat-proxy.grok.com/v1/billing?format=credits" \
        -H "User-Agent: dms-ai-quotas" \
        -H "x-grok-client-mode: cli"

    case "$http_code" in
        2??)
            aiq_parse "Could not parse Grok usage response" '
                def amount: if type == "object" then (.val | number) else number end;
                .config as $c |
                ($c.currentPeriod.end // $c.billingPeriodEnd // null | timestamp) as $reset |
                ($c.onDemandCap | amount) as $cap |
                ($c.onDemandUsed | amount) as $used |
                (
                    if $c.creditUsagePercent != null then
                        [{name: "Billing", kind: "plan", percentUsed: ($c.creditUsagePercent | number | clamp_pct), resetAt: $reset}]
                    elif $cap > 0 then
                        [{name: "Billing", kind: "on_demand", percentUsed: (100 * $used / $cap | clamp_pct), resetAt: $reset}]
                    elif $c.currentPeriod != null or $c.billingPeriodEnd != null then
                        [{name: "Billing", kind: "plan", percentUsed: 0, resetAt: $reset}]
                    else []
                    end
                ) as $entries |
                if ($entries | length) == 0 then
                    {status: "unavailable", reason: "no_quota"}
                else
                    {
                        status: "ok",
                        plan: (if $c.isUnifiedBillingUser == true then "SuperGrok" else "Grok" end),
                        email: (if $email == "" then null else $email end),
                        entries: $entries
                    }
                end
            ' --arg email "$email"
            ;;
        401|403) aiq_status error auth_expired "Grok login expired. Run grok login again." ;;
        *) aiq_http_failure "$http_code" "the Grok usage service" ;;
    esac
}

fetch_grok() {
    auth="${GROK_HOME:-$HOME/.grok}/auth.json"
    grok_select_auth "$auth"
    if [ -z "$access_token" ]; then
        aiq_status unavailable not_authenticated "Grok is not logged in. Run grok login in a terminal."
        return
    fi
    if grok_login_expired; then
        aiq_status error auth_expired "Grok login expired. Run grok login again."
        return
    fi

    if [ "$grok_kind" = "cursor" ]; then
        grok_fetch_cursor
    else
        grok_fetch_xai
    fi
}
