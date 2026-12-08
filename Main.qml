import QtQuick
import Quickshell
import Quickshell.Io

// The display side of agent usage. All extraction lives behind this plugin's
// bin/agents-usage-update, which runs Omarchy's collectors for every agent but
// Claude and writes one Claude record that carries each configured account.
// This file only discovers the records, watches them for changes, and asks
// for fresh ones. Cross-machine sync from the stock plugin is gone: rate
// limits are per account anyway, and the accounts already live on this box.
Item {
  id: root
  visible: false

  property var settings: ({})

  readonly property string home: Quickshell.env("HOME") || ""
  // Our own copy of the records (see bin/agents-usage-update), so the stock
  // omarchy.agents can keep running beside this one.
  readonly property string usageDir: home + "/.local/state/io.github.cidico.agent-accounts/omarchy/agents/usage"
  readonly property string updater: String(Qt.resolvedUrl("bin/agents-usage-update")).replace(/^file:\/\//, "")

  // ------------------------------------------------------------- discovery

  property var agentIds: []
  property var agents: []
  property int dataRevision: 0

  Process {
    id: listProcess
    running: false
    command: ["find", root.usageDir, "-maxdepth", "1", "-name", "*.json", "-printf", "%f\n"]

    stdout: StdioCollector {
      waitForEnd: true
      onStreamFinished: root.applyAgentListing(text)
    }
  }

  function rescanAgents() {
    if (!listProcess.running) listProcess.running = true
  }

  function applyAgentListing(output) {
    var ids = []
    var lines = String(output || "").split("\n")
    for (var i = 0; i < lines.length; i++) {
      var name = lines[i].trim()
      if (name.slice(-5) === ".json") ids.push(name.slice(0, -5))
    }
    ids.sort()
    // Same list, same objects: reassigning the model would tear down every
    // FileView just to build identical ones.
    if (JSON.stringify(ids) !== JSON.stringify(agentIds)) agentIds = ids
  }

  Instantiator {
    id: agentInstantiator
    model: root.agentIds

    delegate: Agent {
      required property var modelData
      agentId: modelData
      path: root.usageDir + "/" + modelData + ".json"
      onRecordChanged: root.recordsChanged()
    }

    onObjectAdded: (index, object) => root.rebuildAgents()
    onObjectRemoved: (index, object) => root.rebuildAgents()
  }

  function rebuildAgents() {
    var result = []
    for (var i = 0; i < agentInstantiator.count; i++) {
      var agent = agentInstantiator.objectAt(i)
      if (agent) result.push(agent)
    }
    agents = result
    recordsChanged()
  }

  function recordsChanged() {
    dataRevision++
    scheduleLimitsRetry()
  }

  // A collector that could not reach its limits endpoint at all writes
  // retryAdvised; honor it with one sooner try for just that agent.
  property var retryAgentIds: []

  Timer {
    id: limitsRetry
    interval: 30000
    repeat: false
    onTriggered: root.runUpdate("limits", root.retryAgentIds)
  }

  function scheduleLimitsRetry() {
    var advising = []
    for (var i = 0; i < agents.length; i++) {
      var record = agents[i] ? agents[i].record : null
      if (record && record.retryAdvised === true && providerEnabled(String(record.id || "")))
        advising.push(String(record.id))
    }
    retryAgentIds = advising
    if (advising.length > 0) limitsRetry.restart()
    else limitsRetry.stop()
  }

  Component.onCompleted: rescanAgents()

  // -------------------------------------------------------------- refresh

  property int refreshIntervalSec: Math.max(30, Number(setting("refreshIntervalSec", 1800)))
  property string pendingUpdateKind: ""

  // The first refresh can fire before the bar hands over this widget's
  // settings; an account list arriving (or changing) later deserves a rerun
  // rather than half an hour under the auto-discovered names.
  readonly property string accountsKey: JSON.stringify(accountsSetting())
  onAccountsKeyChanged: runUpdate("limits")

  // shell.json lists reach QML as sequence wrappers that Array.isArray
  // rejects, so copy the entries into a plain array (as the bar's own
  // Indicators widget does).
  function accountsSetting() {
    var raw = setting("accounts", null)
    var out = []
    if (!raw || typeof raw.length !== "number") return out
    for (var i = 0; i < raw.length; i++) {
      try {
        var entry = JSON.parse(JSON.stringify(raw[i]))
        if (entry && typeof entry === "object") out.push(entry)
      } catch (e) {
      }
    }
    return out
  }

  Timer {
    interval: root.refreshIntervalSec * 1000
    running: true
    repeat: true
    triggeredOnStart: true
    onTriggered: root.runUpdate("normal")
  }

  Process {
    id: updateProcess
    running: false
    onExited: {
      root.rescanAgents()
      if (root.pendingUpdateKind !== "") {
        var kind = root.pendingUpdateKind
        root.pendingUpdateKind = ""
        root.runUpdate(kind)
      }
    }

    stderr: StdioCollector {
      waitForEnd: true
      onStreamFinished: if (text.trim() !== "") console.warn("agents", text.trim())
    }
  }

  function updateCommand(kind, agentIds) {
    var command = [root.updater]
    if (kind === "force") command.push("--force")
    if (kind === "limits") command.push("--limits-only")
    var providers = settings && settings.providers ? settings.providers : {}
    for (var id in providers) {
      if (providers[id] && providers[id].enabled === false) command.push("--except", id)
    }
    var accounts = accountsSetting()
    if (accounts.length > 0) command.push("--accounts", JSON.stringify(accounts))
    if (agentIds) {
      for (var i = 0; i < agentIds.length; i++) command.push(agentIds[i])
    }
    return command
  }

  function runUpdate(kind, agentIds) {
    if (updateProcess.running) {
      // Collapse queued requests to one full rerun; a forced refresh outranks
      // the cheaper kinds it might have been queued behind.
      if (kind === "force" || root.pendingUpdateKind === "") root.pendingUpdateKind = kind
      return
    }
    updateProcess.command = updateCommand(kind, agentIds)
    updateProcess.running = true
  }

  function refresh() { refreshAll(true) }
  function refreshAll(force) { runUpdate(force === true ? "force" : "normal") }

  // Opening the panel wants the numbers that go stale on the wire, not
  // another walk over every transcript on disk.
  function refreshLimits() { runUpdate("limits") }

  // ------------------------------------------------------------- providers

  // An agent earns a place in the bar and the panel by being switched on in
  // settings and having actually produced numbers.
  property var enabledProviders: {
    var rev = dataRevision
    var result = []
    for (var i = 0; i < agents.length; i++) {
      var record = agents[i] ? agents[i].record : null
      if (!record || !record.id) continue
      if (!providerEnabled(String(record.id))) continue
      var display = displayProvider(record)
      if (providerHasData(display)) result.push(display)
    }
    return result
  }

  function providerEnabled(id) {
    if (!settings || !settings.providers || !settings.providers[id]) return true
    return settings.providers[id].enabled !== false
  }

  function providerHasData(p) {
    return numberValue(p.totalPrompts) > 0 || numberValue(p.totalSessions) > 0
      || numberValue(p.activeDays) > 0 || numberValue(p.todayPrompts) > 0
      || numberValue(p.todaySessions) > 0 || (p.limits && p.limits.length > 0)
      || !!p.balance || (p.accounts && p.accounts.length > 0)
  }

  // A prepaid agent's credit ledger.
  function balanceValue(raw) {
    if (!raw || typeof raw !== "object") return null
    var remaining = Number(raw.remaining)
    var funded = Number(raw.funded)
    if (!isFinite(remaining) || remaining < 0) return null
    return {
      remaining: remaining,
      funded: isFinite(funded) && funded > 0 ? funded : 0,
      spent: Math.max(0, Number(raw.spent) || 0),
      currency: String(raw.currency || "USD"),
      estimated: raw.estimated === true
    }
  }

  function displayProvider(record) {
    return {
      providerId: String(record.id),
      providerName: String(record.name || record.id),
      ready: record.ready === true,
      usageStatusText: String(record.usageStatusText || ""),
      authHelpText: String(record.authHelpText || ""),

      limits: Array.isArray(record.limits) ? record.limits : [],
      limitsFetchedAt: numberValue(record.limitsFetchedAt),
      tierLabel: String(record.tierLabel || ""),
      balance: balanceValue(record.balance),

      // Multi-account agents (Claude, via our collector) carry one entry per
      // account plus the collector's pick of which one to spend next.
      accounts: Array.isArray(record.accounts) ? record.accounts : [],
      recommended: String(record.recommended || ""),
      allExhausted: record.allExhausted === true,
      recommendationReason: String(record.recommendationReason || ""),

      // Rich single-account dashboard agents (Antigravity).
      dashboard: record.dashboard === true,
      email: String(record.email || ""),
      tokenSource: String(record.tokenSource || ""),
      openSessions: numberValue(record.openSessions),
      session: record.session || null,
      weekly: record.weekly || null,
      thirdPartyLimits: Array.isArray(record.thirdPartyLimits) ? record.thirdPartyLimits : [],
      pace: record.pace || null,
      sessionPace: record.sessionPace || null,
      tokensInSession: numberValue(record.tokensInSession),
      tokensInWindow: numberValue(record.tokensInWindow),
      tokensInMonth: numberValue(record.tokensInMonth),
      monthDays: Array.isArray(record.monthDays) ? record.monthDays : [],
      periods: record.periods || ({}),

      todayPrompts: numberValue(record.todayPrompts),
      todaySessions: numberValue(record.todaySessions),
      todayTotalTokens: numberValue(record.todayTotalTokens),
      todayTokensByModel: record.todayTokensByModel || ({}),
      recentDays: record.recentDays || [],
      totalPrompts: numberValue(record.totalPrompts),
      totalSessions: numberValue(record.totalSessions),
      activeDays: numberValue(record.activeDays),
      modelUsage: record.modelUsage || ({}),
      hasLocalStats: record.hasLocalStats !== false,
      hasPromptStats: record.hasPromptStats !== false,

      syncEnabled: false,
      syncDeviceCount: 0
    }
  }

  function setting(name, fallback) {
    var value = settings ? settings[name] : undefined
    return value === undefined || value === null ? fallback : value
  }

  // Kept for the panel's footer, which still asks.
  readonly property string syncStatusText: ""

  // ---------------------------------------------------------------- format

  function numberValue(value) {
    var n = Number(value || 0)
    return isFinite(n) ? Math.round(n) : 0
  }

  function formatTokenCount(n) {
    if (n === undefined || n === null) return "0"
    if (n >= 1e9) return (n / 1e9).toFixed(1) + "B"
    if (n >= 1e6) return (n / 1e6).toFixed(n >= 1e8 ? 0 : 1) + "M"
    if (n >= 1e3) return (n / 1e3).toFixed(1) + "K"
    return String(n)
  }

  function modelWordCase(word) {
    if (word === "gpt") return "GPT"
    if (word === "deepseek") return "DeepSeek"
    if (word === "xhigh") return "XHigh"
    return word.charAt(0).toUpperCase() + word.slice(1)
  }

  // Model ids arrive hyphenated with the version split across segments
  // (`claude-opus-4-8`, `gpt-5.6-sol`). Rejoin the numeric run into one
  // version and title-case the words around it.
  function friendlyModelName(id) {
    if (!id) return "Unknown"
    var name = String(id).replace(/^claude-/, "").replace(/-\d{8}$/, "")
    var parts = name.split("-")
    var words = []
    var version = []
    for (var i = 0; i < parts.length; i++) {
      var part = parts[i]
      if (part === "") continue
      if (/^\d/.test(part)) {
        version.push(part)
        continue
      }
      if (version.length > 0) {
        words.push(version.join("."))
        version = []
      }
      words.push(modelWordCase(part))
    }
    if (version.length > 0) words.push(version.join("."))
    return words.length > 0 ? words.join(" ") : "Unknown"
  }
}
