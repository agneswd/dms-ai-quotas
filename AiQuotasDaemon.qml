import QtQuick
import Quickshell.Io
import qs.Common
import qs.Services
import qs.Modules.Plugins

PluginComponent {
    id: root
    pluginId: "aiQuotas"

    // Plugin settings passed to fetch-usage.sh as environment variables, never as
    // arguments. Only Deftrouter defaults to off. Each value setting names the
    // toggle of its provider, so a key goes only to a fetch of that provider.
    readonly property var toggleSettings: ({
        claudeEnabled: "AIQ_CLAUDE_ENABLED",
        codexEnabled: "AIQ_CODEX_ENABLED",
        copilotEnabled: "AIQ_COPILOT_ENABLED",
        openCodeEnabled: "AIQ_OPENCODE_ENABLED",
        zaiEnabled: "AIQ_ZAI_ENABLED",
        kimiEnabled: "AIQ_KIMI_ENABLED",
        deepSeekEnabled: "AIQ_DEEPSEEK_ENABLED",
        openRouterEnabled: "AIQ_OPENROUTER_ENABLED",
        deftrouterEnabled: "AIQ_DEFTROUTER_ENABLED",
        mistralEnabled: "AIQ_MISTRAL_ENABLED",
        grokEnabled: "AIQ_GROK_ENABLED",
        antigravityEnabled: "AIQ_ANTIGRAVITY_ENABLED"
    })
    readonly property var valueSettings: ({
        openCodeApiKey: { env: "OPENCODE_GO_API_KEY", toggle: "openCodeEnabled" },
        zaiApiKey: { env: "ZAI_API_KEY", toggle: "zaiEnabled" },
        zaiRegion: { env: "ZAI_API_HOST", toggle: "zaiEnabled" },
        kimiApiKey: { env: "KIMI_API_KEY", toggle: "kimiEnabled" },
        deepSeekApiKey: { env: "DEEPSEEK_API_KEY", toggle: "deepSeekEnabled" },
        openRouterApiKey: { env: "OPENROUTER_API_KEY", toggle: "openRouterEnabled" },
        deftrouterApiKey: { env: "DEFTROUTER_API_KEY", toggle: "deftrouterEnabled" },
        mistralApiKey: { env: "MISTRAL_API_KEY", toggle: "mistralEnabled" }
    })

    property int refreshInterval: pluginData.refreshInterval || 60
    property string pluginDir: {
        var url = Qt.resolvedUrl(".")
        var path = url.toString()
        if (path.indexOf("file://") === 0) path = path.substring(7)
        return path
    }

    property var usageData: null
    // Fetch requests are serialized. A queued full fetch replaces a queued local fetch.
    property bool fetchQueued: false
    property bool queuedForce: false
    property bool queuedFresh: false
    property bool queuedLocalOnly: false
    property bool activeForce: false
    property bool activeFresh: false
    property bool activeLocalOnly: false
    // Popout refresh requests: the newest one handled, and when the last one ran.
    property real lastRefreshRequest: 0
    property real lastPopoutFetch: 0
    readonly property int popoutFetchSpacing: 20000
    property string lastFetchSignature: ""

    // Environment for one fetch, without the force flag. A value typed into
    // the settings wins; an empty field leaves the variable unset, so the
    // fetch keeps whatever the session environment or the keyring provides.
    // Assigning "" would erase an inherited key. The local providers use no
    // value settings, so a local fetch gets none.
    function settingsEnvironment(localOnly) {
        var env = {}
        for (var toggle in toggleSettings) {
            var enabled = toggle === "deftrouterEnabled" ? pluginData[toggle] === true : pluginData[toggle] !== false
            env[toggleSettings[toggle]] = enabled ? "1" : "0"
        }
        if (localOnly) return env
        for (var setting in valueSettings) {
            var spec = valueSettings[setting]
            if (pluginData[setting] && env[toggleSettings[spec.toggle]] === "1")
                env[spec.env] = String(pluginData[setting])
        }
        return env
    }

    Timer {
        id: refreshTimer
        interval: root.refreshInterval * 1000
        running: true
        repeat: true
        triggeredOnStart: false
        onTriggered: root.requestFetch()
    }

    // These providers read local snapshots first and limit their own API calls,
    // so refreshing them often is cheap. New usage shows within seconds instead
    // of one refresh interval.
    readonly property var localProviders: ["claude", "codex", "antigravity"]

    Timer {
        interval: 15000
        running: root.pluginData.claudeEnabled !== false || root.pluginData.codexEnabled !== false
            || root.pluginData.antigravityEnabled !== false
        repeat: true
        onTriggered: root.requestLocalFetch()
    }

    Process {
        id: fetchProcess
        command: ["sh", root.pluginDir + "fetch-usage.sh"]
        environment: {
            var env = root.settingsEnvironment(root.activeLocalOnly)
            env.AIQ_FORCE_REFRESH = root.activeForce ? "1" : "0"
            // The cache must expire before the next timer tick, or a short interval skips every other fetch.
            // A fresh fetch skips the cache, but providers still apply their own API limits.
            env.AIQ_CACHE_TTL = root.activeFresh ? "0" : String(Math.max(0, root.refreshInterval - 5))
            env.AIQ_PROVIDERS = root.activeLocalOnly ? root.localProviders.join(" ") : ""
            return env
        }
        stdout: SplitParser {
            onRead: line => {
                try {
                    var t = line.trim()
                    if (t.length === 0) return
                    root.usageData = JSON.parse(t)
                    pluginService.savePluginState("aiQuotas", "lastData", root.usageData)
                } catch (e) {}
            }
        }
        stderr: SplitParser { onRead: line => {} }
        onExited: code => {
            if (root.queuedLocalOnly) {
                root.queuedLocalOnly = false
                Qt.callLater(root.requestLocalFetch)
            } else if (root.fetchQueued) {
                var force = root.queuedForce
                var fresh = root.queuedFresh
                root.fetchQueued = false
                root.queuedForce = false
                root.queuedFresh = false
                Qt.callLater(function () { root.requestFetch(force, fresh) })
            }
        }
    }

    function fetchSignature() {
        return JSON.stringify(settingsEnvironment())
    }

    // A forced fetch also makes providers ask their APIs now. A fresh fetch only skips the cache.
    function requestFetch(force, fresh) {
        if (fetchProcess.running) {
            fetchQueued = true
            queuedForce = queuedForce || force === true
            queuedFresh = queuedFresh || fresh === true
            queuedLocalOnly = false
            return
        }
        activeForce = force === true
        activeFresh = fresh === true
        activeLocalOnly = false
        fetchProcess.running = true
    }

    // The widget saves refreshRequest when the popout opens. Act on a new request
    // at most once per popoutFetchSpacing, so opening the popout often stays cheap.
    function handleRefreshRequest() {
        var at = pluginService.loadPluginState("aiQuotas", "refreshRequest", 0) || 0
        if (at <= lastRefreshRequest) return
        lastRefreshRequest = at
        var now = Date.now()
        if (now - lastPopoutFetch < popoutFetchSpacing) return
        lastPopoutFetch = now
        requestFetch(false, true)
    }

    // Refresh only the local providers and keep the others from the cache.
    function requestLocalFetch() {
        if (fetchProcess.running) {
            queuedLocalOnly = !fetchQueued
            return
        }
        activeForce = false
        activeFresh = false
        activeLocalOnly = true
        fetchProcess.running = true
    }

    function fetchIfSettingsChanged() {
        var signature = fetchSignature()
        if (lastFetchSignature === "") {
            lastFetchSignature = signature
            return
        }
        if (signature === lastFetchSignature) return
        lastFetchSignature = signature
        requestFetch(true)
    }

    Connections {
        target: root.pluginService
        enabled: root.pluginService !== null
        function onPluginDataChanged(changedPluginId) {
            if (changedPluginId === "aiQuotas")
                Qt.callLater(root.fetchIfSettingsChanged)
        }
    }

    Connections {
        target: root.pluginService
        enabled: root.pluginService !== null
        function onPluginStateChanged(changedPluginId) {
            if (changedPluginId === "aiQuotas")
                root.handleRefreshRequest()
        }
    }

    Component.onCompleted: {
        try {
            var c = pluginService.loadPluginState("aiQuotas", "lastData", null)
            if (c) root.usageData = c
            // A request saved before this start is old, so it does not count.
            root.lastRefreshRequest = pluginService.loadPluginState("aiQuotas", "refreshRequest", 0) || 0
        } catch (e) {}
        // PluginComponent loads pluginData after child completion; defer the first request.
        Qt.callLater(function () {
            root.lastFetchSignature = root.fetchSignature()
            root.requestFetch(false)
        })
    }
}
