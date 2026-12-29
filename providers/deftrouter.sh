# Deftrouter spendable Credits for this key, after reservations.
# Env: DEFTROUTER_API_KEY, AIQ_VAULT_DEFTROUTER

fetch_deftrouter() {
    key="${DEFTROUTER_API_KEY:-}"
    [ -n "$key" ] || key=$(aiq_vault_key deftrouter)
    if [ -z "$key" ]; then
        aiq_status unavailable not_authenticated "Set your Deftrouter API key in plugin settings, or AIQ_VAULT_DEFTROUTER for a keyring entry."
        return
    fi

    headers=$(aiq_headers deftrouter "Authorization: Bearer $key")
    aiq_request "$headers" https://api.deftrouter.com/v1/balance --no-location

    case "$http_code" in
        200)
            aiq_parse "Could not parse Deftrouter balance response" '
                select(.object == "balance") |
                .available_credits | select(type == "number" and isfinite and . >= 0) |
                {status: "ok", balances: [{currency: "Credits", total: tostring}]}
            '
            ;;
        401) aiq_status error auth_expired "Deftrouter rejected this API key. Check the key in plugin settings." ;;
        403) aiq_status error access_denied "Deftrouter denied balance access for this key." ;;
        *) aiq_http_failure "$http_code" "the Deftrouter API" ;;
    esac
}
