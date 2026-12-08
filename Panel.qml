import QtQuick
import QtQuick.Controls
import Quickshell
import Quickshell.Io
import qs.Commons
import qs.Ui

Panel {
  id: root
  moduleName: "io.github.cidico.agent-accounts"
  ipcTarget: "io.github.cidico.agent-accounts"
  manageIpc: false

  readonly property color foreground: bar ? bar.foreground : Color.foreground
  readonly property color urgent: bar ? bar.urgent : Color.urgent
  readonly property color dim: Qt.darker(foreground, 1.55)
  readonly property color surface: Color.popups.background
  readonly property color track: Style.selectedFillFor(foreground, Color.accent)
  readonly property string fontFamily: bar ? bar.fontFamily : Style.font.family

  readonly property var providers: usage.enabledProviders
  // The selection follows the view/provider id ("overview" is the landing
  // summary across all providers whenever more than one is active).
  property string selectedProviderId: "overview"
  readonly property bool isOverview: selectedProviderId === "overview" && providers.length > 1
  readonly property int providerIndex: {
    for (var i = 0; i < providers.length; i++)
      if (providers[i].providerId === selectedProviderId) return i
    return 0
  }
  readonly property var provider: (!isOverview && providers.length > 0) ? providers[providerIndex] : null

  // Ordered navigation tabs: Overview first when there are multiple providers,
  // followed by each enabled provider.
  readonly property var navTabs: {
    var out = []
    if (providers.length > 1) out.push({ id: "overview", label: "Overview" })
    for (var i = 0; i < providers.length; i++)
      out.push({ id: providers[i].providerId, label: shortProviderName(providers[i].providerName) })
    return out
  }
  readonly property int navIndex: {
    for (var i = 0; i < navTabs.length; i++)
      if (navTabs[i].id === selectedProviderId) return i
    return 0
  }

  property bool cursorActive: false

  // Countdowns and "updated" read this instead of Date.now() so the
  // panel keeps telling the truth while it sits open.
  property double nowMs: Date.now()

  readonly property var limits: limitWindows(provider)
  readonly property var models: modelRows(provider)
  readonly property var headline: bindingWindow(provider)
  readonly property var balance: provider ? (provider.balance || null) : null
  // A prepaid account runs low the way a subscription window fills up: the
  // last 10% of the funded credits lights the same alarm.
  readonly property bool balanceAlarming: !!balance && balance.funded > 0
    && balance.remaining / balance.funded <= 0.1
  // ------------------------------------------------------------ accounts
  //
  // A provider whose record carries accounts (Claude, through this plugin's
  // collector) gets the decision-first view: which account to spend now, one
  // tile per account, the pace of each weekly window, and tokens per day.

  readonly property color accent: Color.accent
  // "In use" reads blue-grey beside the theme's accent: foreground pulled toward steel.
  readonly property color secondary: Qt.tint(foreground, Qt.rgba(0.45, 0.62, 0.82, 0.45))
  // Distinct mint/emerald tint for Antigravity / Gemini in combined views.
  readonly property color geminiTint: Qt.tint(foreground, Qt.rgba(0.35, 0.82, 0.58, 0.52))
  // Light, warm mark for "where linear pace would put you".
  readonly property color paceMark: Qt.tint("#ffffff", Qt.rgba(accent.r, accent.g, accent.b, 0.4))
  readonly property color faint: Qt.darker(foreground, 2.1)

  readonly property bool isClaude: !isOverview && !!provider && (provider.accounts || []).length > 0
  readonly property bool isRich: !isOverview && !isClaude && !!provider && provider.dashboard === true
  readonly property bool isDashboard: isOverview || isClaude || isRich
  readonly property var accounts: isClaude ? provider.accounts : []
  readonly property var claudeAccounts: accountsProvider ? (accountsProvider.accounts || []) : []
  readonly property var geminiProvider: {
    for (var i = 0; i < providers.length; i++)
      if (providers[i].providerId === "agy" || providers[i].dashboard === true) return providers[i]
    return null
  }
  readonly property var otherProviders: {
    var out = []
    for (var i = 0; i < providers.length; i++) {
      var p = providers[i]
      if (p === accountsProvider || p === geminiProvider) continue
      out.push(p)
    }
    return out
  }
  readonly property var recommendedAccount: {
    for (var i = 0; i < accounts.length; i++)
      if (accounts[i].id === provider.recommended) return accounts[i]
    return accounts.length > 0 ? accounts[0] : null
  }
  // The bar icon and right click speak for the multi-account provider even
  // while another tab is selected.
  readonly property var accountsProvider: {
    for (var i = 0; i < providers.length; i++)
      if ((providers[i].accounts || []).length > 0) return providers[i]
    return null
  }
  readonly property var launchTarget: {
    var p = accountsProvider
    if (!p) return null
    for (var i = 0; i < p.accounts.length; i++)
      if (p.accounts[i].id === p.recommended) return p.accounts[i]
    return p.accounts[0]
  }

  readonly property bool alarming: (!!accountsProvider && accountsProvider.allExhausted)
    || (!isClaude && !!headline && headline.percent >= 0.9) || balanceAlarming

  function clamp(v, lo, hi) { return Math.max(lo, Math.min(hi, v)) }
  function alpha(c, a) { return Qt.rgba(c.r, c.g, c.b, a) }

  // Canvas wants CSS strings; a color's own alpha survives unless overridden.
  function css(c, a) {
    return "rgba(" + Math.round(c.r * 255) + "," + Math.round(c.g * 255) + "," + Math.round(c.b * 255)
      + "," + (a === undefined ? c.a : a) + ")"
  }

  function accountIndex(acc) {
    for (var i = 0; i < accounts.length; i++) if (accounts[i].id === acc.id) return i
    return 0
  }

  // Color follows the account, not the recommendation, so the charts don't
  // swap hues when the pick flips.
  function accountColor(index) {
    var palette = [root.accent, root.secondary,
      Qt.tint(root.foreground, Qt.rgba(0.45, 0.8, 0.5, 0.45)),
      Qt.tint(root.foreground, Qt.rgba(0.8, 0.5, 0.8, 0.45))]
    return palette[index % palette.length]
  }

  function pct(f) { return Math.round(Number(f || 0) * 100) + "%" }
  function pad2(n) { return (n < 10 ? "0" : "") + n }

  function whenLabel(iso) {
    var d = new Date(String(iso || ""))
    if (!isFinite(d.getTime())) return "—"
    return ["Sun", "Mon", "Tue", "Wed", "Thu", "Fri", "Sat"][d.getDay()] + " " + pad2(d.getHours()) + ":" + pad2(d.getMinutes())
  }

  function clockLabel(iso) {
    var d = new Date(String(iso || ""))
    return isFinite(d.getTime()) ? pad2(d.getHours()) + ":" + pad2(d.getMinutes()) : "—"
  }

  // A weekday is enough within the week; further out it needs the date.
  function deadlineLabel(iso) {
    var d = new Date(String(iso || ""))
    if (!isFinite(d.getTime())) return "—"
    if (msUntil(iso) < 6 * 86400000) return whenLabel(iso)
    return ["Jan", "Feb", "Mar", "Apr", "May", "Jun", "Jul", "Aug", "Sep", "Oct", "Nov", "Dec"][d.getMonth()] + " " + d.getDate()
  }

  function msUntil(iso) {
    var t = new Date(String(iso || "")).getTime()
    return isFinite(t) ? t - root.nowMs : -1
  }

  function ageText(ms) {
    if (!(ms > 0)) return "never"
    var s = (root.nowMs - ms) / 1000
    if (s < 90) return "just now"
    if (s < 3600) return Math.round(s / 60) + " min ago"
    if (s < 172800) return Math.round(s / 3600) + "h ago"
    return Math.round(s / 86400) + "d ago"
  }

  function shortProviderName(name) { return String(name || "").replace(/ Code$/, "").replace(/^GitHub /, "") }

  function sessionStarted(acc) { return !!acc && !!acc.session && String(acc.session.resetsAt || "") !== "" }

  function accountScopedLimits(acc) {
    var out = []
    var list = acc && acc.limits ? acc.limits : []
    for (var i = 0; i < list.length; i++) {
      if (list[i] && list[i].kind === "weekly_scoped") out.push(list[i])
    }
    return out
  }

  function hasAnyClaudeSession() {
    for (var i = 0; i < accounts.length; i++) if (accounts[i] && accounts[i].session) return true
    return false
  }

  function hasAnyClaudeScoped() {
    for (var i = 0; i < accounts.length; i++) if (accountScopedLimits(accounts[i]).length > 0) return true
    return false
  }

  // One quiet line per tile when its numbers can't be taken at face value.
  function accountNotice(acc) {
    if (!acc) return ""
    if (acc.authStatus === "missing") return "signed out · open to sign in"
    if (!acc.weekly)
      return "limits unavailable" + (acc.limitsFetchedAtMs > 0 ? " · last read " + ageText(acc.limitsFetchedAtMs) : "")
    if (acc.authStatus === "expired") return "sign-in expired " + ageText(acc.authExpiresAtMs) + " · opening renews it"
    if (root.nowMs - acc.limitsFetchedAtMs > 60 * 60000) return "limits read " + ageText(acc.limitsFetchedAtMs)
    return ""
  }

  function launchAccount(acc) {
    if (!acc || !Array.isArray(acc.launch) || acc.launch.length === 0) return
    // No permission flag: each account's own settings.json decides, the same
    // as running `claude` by hand.
    Util.execArgv(["omarchy-launch-tui", "--app-id=org.omarchy.agent"].concat(acc.launch))
    root.close()
  }

  function limitsAgeMs() {
    var newest = 0
    for (var i = 0; i < accounts.length; i++) newest = Math.max(newest, Number(accounts[i].limitsFetchedAtMs || 0))
    return newest
  }

  // "Fable weekly: P 3% · W 21%" — every model-scoped weekly window, across accounts.
  function scopedChips() {
    var byModel = {}
    var order = []
    for (var i = 0; i < accounts.length; i++) {
      var limits = accounts[i].limits || []
      for (var j = 0; j < limits.length; j++) {
        if (limits[j].kind !== "weekly_scoped") continue
        var model = String(limits[j].model || limits[j].title)
        if (!byModel[model]) { byModel[model] = []; order.push(model) }
        byModel[model].push(String(accounts[i].name || "?").charAt(0).toUpperCase() + " " + pct(limits[j].percent))
      }
    }
    var out = []
    for (var k = 0; k < order.length; k++) out.push(order[k] + " weekly: " + byModel[order[k]].join(" · "))
    return out
  }

  function reasonText() {
    if (!isClaude) return ""
    return String(provider.recommendationReason || "")
  }

  function escapeHtml(text) {
    return String(text || "").replace(/&/g, "&amp;").replace(/</g, "&lt;").replace(/>/g, "&gt;")
  }

  // ---------------------------------------------------------------- periods
  //
  // The model table sums one span at a time: each account's current weekly
  // window, the window before it, or this calendar month.

  readonly property var periodChoices: [
    { id: "window", label: "This window" },
    { id: "previousWindow", label: "Last window" },
    { id: "month", label: "Month" }
  ]
  property string period: "window"

  readonly property var monthNames: ["Jan", "Feb", "Mar", "Apr", "May", "Jun", "Jul", "Aug", "Sep", "Oct", "Nov", "Dec"]
  readonly property var monthLongNames: ["January", "February", "March", "April", "May", "June", "July",
    "August", "September", "October", "November", "December"]

  function periodIndex() {
    for (var i = 0; i < periodChoices.length; i++) if (periodChoices[i].id === period) return i
    return 0
  }

  function cyclePeriod() { period = periodChoices[(periodIndex() + 1) % periodChoices.length].id }

  function accountPeriod(acc, id) {
    var periods = acc && acc.periods ? acc.periods : {}
    if (periods[id]) return periods[id]
    // Records written before periods existed still carry this window.
    if (id === "window" && acc && acc.windowModelTokens) return { byModel: acc.windowModelTokens }
    return null
  }

  function shortDate(ms) {
    var d = new Date(ms)
    return monthNames[d.getMonth()] + " " + d.getDate()
  }

  // "Oct 7–14", or "Sep 30–Oct 7" when the span crosses a month.
  function rangeText(startMs, endMs) {
    var a = new Date(startMs), b = new Date(endMs)
    if (a.getMonth() === b.getMonth()) return shortDate(startMs) + "–" + b.getDate()
    return shortDate(startMs) + "–" + shortDate(endMs)
  }

  // Under each account's name in the model table: the span it sums, and for
  // a weekly window how much of the limit it used (the last window's is the
  // last reading the log took before its reset).
  function periodCaption(acc, id) {
    var p = accountPeriod(acc, id)
    if (!p || !(p.startMs > 0)) return "—"
    var text = rangeText(p.startMs, p.endMs)
    var used = id === "window" ? (acc.weekly ? acc.weekly.percent : null)
      : (id === "previousWindow" ? p.finalPercent : null)
    if (used !== null && used !== undefined) text += " · " + pct(used)
    return text
  }

  // ------------------------------------------------------------------ month

  // This month's calendar, recomputed from nowMs so a panel left open across
  // midnight, or into the 1st, moves with the clock.
  function monthFrame() {
    var now = new Date(root.nowMs)
    var y = now.getFullYear(), m = now.getMonth()
    return {
      year: y,
      month: m,
      days: new Date(y, m + 1, 0).getDate(),
      today: now.getDate() - 1,
      startMs: new Date(y, m, 1).getTime(),
      endMs: new Date(y, m + 1, 1).getTime(),
      prefix: y + "-" + pad2(m + 1) + "-"
    }
  }

  // An account's tokens for each day of the month, day 1 at index 0.
  function monthValues(acc, frame) {
    var values = []
    for (var i = 0; i < frame.days; i++) values.push(0)
    // Records written before monthDays existed only know the last week.
    var list = acc.monthDays || (acc.recentDays || []).map(function(d) { return { date: d.date, tokens: d.messageCount } })
    for (var j = 0; j < list.length; j++) {
      var date = String(list[j].date || "")
      if (date.indexOf(frame.prefix) !== 0) continue
      var day = Number(date.slice(frame.prefix.length)) - 1
      if (day >= 0 && day < frame.days) values[day] += Number(list[j].tokens || 0)
    }
    return values
  }

  // Every weekly reset of an account that falls inside the month, past and
  // upcoming, at its hour within its day (`at` counts days from the 1st).
  function monthResets(acc, frame) {
    var out = []
    var start = acc && acc.pace ? Number(acc.pace.windowStartMs || 0) : 0
    if (!(start > 0)) return out
    var week = 7 * 24 * 3600 * 1000
    for (var t = start - Math.floor((start - frame.startMs) / week) * week; t < frame.endMs; t += week) {
      var d = new Date(t)
      out.push({ ms: t, day: d.getDate() - 1, at: d.getDate() - 1 + (d.getHours() + d.getMinutes() / 60) / 24 })
    }
    return out
  }

  function monthDayTooltip(index) {
    var frame = monthFrame()
    if (index < 0 || index > frame.today) return ""
    var date = new Date(frame.year, frame.month, index + 1)
    var head = (index === frame.today ? "Today" : ["Sun", "Mon", "Tue", "Wed", "Thu", "Fri", "Sat"][date.getDay()])
      + ", " + monthNames[frame.month] + " " + (index + 1)
    var parts = [head]
    var sum = 0
    for (var i = 0; i < accounts.length; i++) {
      var value = monthValues(accounts[i], frame)[index]
      sum += value
      parts.push(accounts[i].name + " " + usage.formatTokenCount(value))
    }
    if (accounts.length > 1) parts.push(usage.formatTokenCount(sum) + " total")
    for (var j = 0; j < accounts.length; j++) {
      var resets = monthResets(accounts[j], frame)
      for (var r = 0; r < resets.length; r++) {
        if (resets[r].day !== index) continue
        var at = new Date(resets[r].ms)
        parts.push(accounts[j].name + " reset" + (resets[r].ms > root.nowMs ? "s " : " ")
          + pad2(at.getHours()) + ":" + pad2(at.getMinutes()))
      }
    }
    return parts.join(" · ")
  }

  // ---------------------------------------------------------------- charts

  function canvasFont(bold, size) {
    return (bold ? "bold " : "") + (size || Style.font.caption) + "px \"" + root.fontFamily + "\""
  }

  function dashLine(ctx, x1, y1, x2, y2, dash, gap) {
    var dx = x2 - x1, dy = y2 - y1
    var length = Math.sqrt(dx * dx + dy * dy)
    if (length <= 0) return
    var ux = dx / length, uy = dy / length
    ctx.beginPath()
    for (var t = 0; t < length; t += dash + gap) {
      var end = Math.min(length, t + dash)
      ctx.moveTo(x1 + ux * t, y1 + uy * t)
      ctx.lineTo(x1 + ux * end, y1 + uy * end)
    }
    ctx.stroke()
  }

  // Used share of each account's weekly window against the share of that
  // window already gone. The diagonal is linear pace: under it, allowance is
  // left over at the reset; over it, the account runs dry first.
  function paintPace(ctx, w, h, accts) {
    ctx.reset()
    // Sized to be read at a glance: body-size labels, a taller plot.
    var fs = Style.font.body
    var left = Style.space(42), right = Style.space(6), top = Style.space(18), bottom = Style.space(26)
    var pw = Math.max(1, w - left - right), ph = Math.max(1, h - top - bottom)
    function X(f) { return left + pw * root.clamp(f, 0, 1) }
    function Y(p) { return top + ph * (1 - root.clamp(p, 0, 1)) }

    ctx.font = canvasFont(false, fs)
    ctx.textBaseline = "middle"
    ctx.lineWidth = 1
    var grid = [[0, "0"], [0.25, "25%"], [0.5, "50%"], [0.75, "75%"], [1, "100%"]]
    for (var g = 0; g < grid.length; g++) {
      ctx.strokeStyle = css(root.foreground, grid[g][0] === 0 ? 0.2 : 0.1)
      if (grid[g][0] === 0) {
        ctx.beginPath(); ctx.moveTo(left, Y(0)); ctx.lineTo(left + pw, Y(0)); ctx.stroke()
      } else {
        dashLine(ctx, left, Y(grid[g][0]), left + pw, Y(grid[g][0]), 2, 3)
      }
      ctx.fillStyle = css(root.foreground, 0.4)
      ctx.textAlign = "right"
      ctx.fillText(grid[g][1], left - Style.space(6), Y(grid[g][0]))
    }

    ctx.strokeStyle = css(root.foreground, 0.32)
    dashLine(ctx, X(0), Y(0), X(1), Y(1), 4, 4)
    // Written along the diagonal, just under it, so it never sits on a curve's label.
    ctx.save()
    ctx.translate(X(0.62), Y(0.62))
    ctx.rotate(Math.atan2(-ph, pw))
    ctx.fillStyle = css(root.foreground, 0.45)
    ctx.textAlign = "center"
    ctx.fillText("linear pace", 0, fs * 0.9)
    ctx.restore()

    var labels = []
    for (var i = 0; i < accts.length; i++) {
      var a = accts[i]
      if (!a.pace || !a.weekly) continue
      var color = accountColor(i)
      var ef = a.pace.elapsedFraction
      var now = a.weekly.percent
      var pts = (a.pace.series || []).slice()
      if (pts.length === 0 || pts[0][0] > 0) pts.unshift([0, 0])
      pts.push([ef, now])

      ctx.strokeStyle = css(color)
      ctx.lineWidth = 3
      ctx.lineJoin = "round"
      ctx.lineCap = "round"
      ctx.beginPath()
      ctx.moveTo(X(pts[0][0]), Y(pts[0][1]))
      for (var k = 1; k < pts.length; k++) ctx.lineTo(X(pts[k][0]), Y(pts[k][1]))
      ctx.stroke()

      ctx.lineWidth = 2
      ctx.strokeStyle = css(color, 0.75)
      dashLine(ctx, X(ef), Y(now), X(1), Y(a.pace.projectedAtReset), 3, 4)

      ctx.fillStyle = css(color)
      ctx.strokeStyle = css(root.surface)
      ctx.lineWidth = 1.5
      ctx.beginPath()
      ctx.arc(X(ef), Y(now), Style.space(5.5), 0, Math.PI * 2)
      ctx.fill()
      ctx.stroke()

      ctx.font = canvasFont(true, fs)
      // Late in the window the right edge belongs to the projection labels,
      // so the current value moves to the left of its dot.
      if (ef > 0.75) {
        ctx.textAlign = "right"
        ctx.fillText(pct(now), X(ef) - Style.space(10), root.clamp(Y(now), fs / 2, top + ph - fs / 2))
      } else {
        ctx.textAlign = "center"
        ctx.fillText(pct(now), X(ef), Math.max(fs / 2, Y(now) - Style.space(14)))
      }
      labels.push({ y: Y(a.pace.projectedAtReset) - Style.space(12), text: a.name + " → ~" + pct(a.pace.projectedAtReset), color: color })
    }

    // Projection labels at the right edge, nudged apart when they meet.
    labels.sort(function(p, q) { return p.y - q.y })
    for (var l = 0; l < labels.length; l++) {
      labels[l].y = root.clamp(labels[l].y, fs / 2, top + ph - fs / 2)
      if (l > 0 && labels[l].y - labels[l - 1].y < fs + 4) labels[l].y = labels[l - 1].y + fs + 4
      ctx.font = canvasFont(true, fs)
      ctx.textAlign = "right"
      ctx.fillStyle = css(labels[l].color)
      ctx.fillText(labels[l].text, X(1) - Style.space(2), labels[l].y)
    }

    ctx.font = canvasFont(false, fs)
    ctx.fillStyle = css(root.foreground, 0.4)
    ctx.textAlign = "left"
    ctx.fillText("window start", X(0), h - fs / 2 - 1)
    ctx.textAlign = "right"
    ctx.fillText("reset", X(1), h - fs / 2 - 1)
  }

  // Tokens per day of this month, day 1 to its last, one line per account;
  // days still ahead stay empty. Each day owns a column, so a weekly reset
  // lands at its hour inside its day, and weekends read as faint bands.
  // Returns the plot's geometry so hovering can find the day under the mouse.
  function paintDays(ctx, w, h, accts, hover) {
    ctx.reset()
    var fs = Style.font.caption
    var frame = monthFrame()
    var n = frame.days
    var last = frame.today

    var peak = 1
    var series = []
    for (var a = 0; a < accts.length; a++) {
      var values = monthValues(accts[a], frame)
      for (var v = 0; v <= last; v++) peak = Math.max(peak, values[v])
      series.push(values)
    }

    ctx.font = canvasFont(false)
    var peakLabel = usage.formatTokenCount(peak)
    var left = Math.max(Style.space(30), ctx.measureText(peakLabel).width + Style.space(10))
    var right = Style.space(8), top = Style.space(10), bottom = Style.space(22)
    var pw = Math.max(1, w - left - right), ph = Math.max(1, h - top - bottom)
    function T(days) { return left + pw * root.clamp(days, 0, n) / n }
    function X(idx) { return T(idx + 0.5) }
    function Y(val) { return top + ph * (1 - val / peak) }

    for (var e = 0; e < n; e++) {
      var weekday = new Date(frame.year, frame.month, e + 1).getDay()
      if (weekday !== 0 && weekday !== 6) continue
      ctx.fillStyle = css(root.foreground, 0.035)
      ctx.fillRect(T(e), top, pw / n, ph)
    }

    ctx.textBaseline = "middle"
    ctx.lineWidth = 1
    ctx.strokeStyle = css(root.foreground, 0.16)
    ctx.beginPath(); ctx.moveTo(left, Y(0)); ctx.lineTo(left + pw, Y(0)); ctx.stroke()
    ctx.strokeStyle = css(root.foreground, 0.08)
    dashLine(ctx, left, Y(peak), left + pw, Y(peak), 2, 3)
    ctx.fillStyle = css(root.foreground, 0.4)
    ctx.textAlign = "right"
    ctx.fillText("0", left - Style.space(6), Y(0))
    ctx.fillText(peakLabel, left - Style.space(6), Y(peak))

    // Resets first, so the lines run over them. Ones still ahead are fainter.
    for (var r = 0; r < accts.length; r++) {
      var resetColor = accountColor(r)
      var resets = monthResets(accts[r], frame)
      for (var k = 0; k < resets.length; k++) {
        var x = T(resets[k].at)
        var ahead = resets[k].ms > root.nowMs
        ctx.strokeStyle = css(resetColor, ahead ? 0.3 : 0.55)
        ctx.lineWidth = 1
        dashLine(ctx, x, top, x, Y(0), 2, 3)
        ctx.fillStyle = css(resetColor, ahead ? 0.45 : 0.85)
        ctx.beginPath()
        ctx.moveTo(x - Style.space(3.5), top - Style.space(6))
        ctx.lineTo(x + Style.space(3.5), top - Style.space(6))
        ctx.lineTo(x, top)
        ctx.closePath()
        ctx.fill()
      }
    }

    if (hover >= 0) {
      ctx.strokeStyle = css(root.foreground, 0.28)
      ctx.lineWidth = 1
      ctx.beginPath(); ctx.moveTo(X(hover), top); ctx.lineTo(X(hover), Y(0)); ctx.stroke()
    }

    for (var s = 0; s < series.length; s++) {
      var color = accountColor(s)
      var vals = series[s]
      ctx.fillStyle = css(color, 0.12)
      ctx.beginPath()
      ctx.moveTo(X(0), Y(0))
      for (var p = 0; p <= last; p++) ctx.lineTo(X(p), Y(vals[p]))
      ctx.lineTo(X(last), Y(0))
      ctx.closePath()
      ctx.fill()

      ctx.strokeStyle = css(color)
      ctx.lineWidth = 2
      ctx.lineJoin = "round"
      ctx.lineCap = "round"
      ctx.beginPath()
      ctx.moveTo(X(0), Y(vals[0]))
      for (var q = 1; q <= last; q++) ctx.lineTo(X(q), Y(vals[q]))
      ctx.stroke()

      var marks = hover >= 0 && hover !== last ? [last, hover] : [last]
      for (var m = 0; m < marks.length; m++) {
        ctx.fillStyle = css(color)
        ctx.strokeStyle = css(root.surface)
        ctx.lineWidth = 1.5
        ctx.beginPath()
        ctx.arc(X(marks[m]), Y(vals[marks[m]]), Style.space(3), 0, Math.PI * 2)
        ctx.fill()
        ctx.stroke()
      }
    }

    // Day numbers every five days, and "Today" where the lines end; a number
    // that would touch it gives way.
    ctx.textAlign = "center"
    ctx.font = canvasFont(true)
    var todayHalf = ctx.measureText("Today").width / 2
    ctx.font = canvasFont(false)
    for (var t = 0; t < n; t++) {
      if (t === last || (t !== 0 && (t + 1) % 5 !== 0)) continue
      var label = String(t + 1)
      if (Math.abs(X(t) - X(last)) < todayHalf + ctx.measureText(label).width / 2 + Style.space(4)) continue
      ctx.fillStyle = css(root.foreground, 0.4)
      ctx.fillText(label, X(t), h - fs / 2 - 1)
    }
    ctx.font = canvasFont(true)
    ctx.fillStyle = css(root.foreground)
    ctx.textAlign = X(last) - todayHalf < left ? "left" : (X(last) + todayHalf > w ? "right" : "center")
    ctx.fillText("Today", ctx.textAlign === "left" ? left : (ctx.textAlign === "right" ? w : X(last)), h - fs / 2 - 1)

    return { left: left, width: pw, days: n, last: last }
  }

  readonly property var richPeriodChoices: [
    { id: "session", label: "5h" },
    { id: "window", label: "Week" },
    { id: "today", label: "Today" },
    { id: "month", label: "Month" }
  ]
  property string richPeriod: "window"

  readonly property var richPaceChoices: [
    { id: "weekly", label: "7d weekly" },
    { id: "session", label: "5h session" }
  ]
  property string richPaceMode: "weekly"

  function richPeriodIndex() {
    for (var i = 0; i < richPeriodChoices.length; i++) if (richPeriodChoices[i].id === richPeriod) return i
    return 0
  }

  function cycleRichPeriod() { richPeriod = richPeriodChoices[(richPeriodIndex() + 1) % richPeriodChoices.length].id }

  function richPaceIndex() {
    for (var i = 0; i < richPaceChoices.length; i++) if (richPaceChoices[i].id === richPaceMode) return i
    return 0
  }

  function richPrimaryWindow(p) {
    if (!p) return null
    return p.weekly || p.session || null
  }

  function richActivePace(p) {
    if (!p) return null
    if (richPaceMode === "session" && p.sessionPace && p.session)
      return { pace: p.sessionPace, win: p.session, kind: "session" }
    if (p.pace && p.weekly)
      return { pace: p.pace, win: p.weekly, kind: "weekly" }
    if (p.pace)
      return { pace: p.pace, win: richPrimaryWindow(p), kind: p.pace.windowKind || "session" }
    if (p.sessionPace && p.session)
      return { pace: p.sessionPace, win: p.session, kind: "session" }
    return null
  }

  function richMonthResets(p, frame) {
    var out = []
    var start = p && p.weekly && p.pace ? Number(p.pace.windowStartMs || 0) : 0
    if (!(start > 0)) return out
    var week = 7 * 24 * 3600 * 1000
    for (var t = start - Math.floor((start - frame.startMs) / week) * week; t < frame.endMs; t += week) {
      var d = new Date(t)
      out.push({ ms: t, day: d.getDate() - 1, at: d.getDate() - 1 + (d.getHours() + d.getMinutes() / 60) / 24 })
    }
    return out
  }

  function richMonthValues(p, frame) {
    var values = []
    for (var i = 0; i < frame.days; i++) values.push(0)
    var list = p && p.monthDays ? p.monthDays : []
    for (var j = 0; j < list.length; j++) {
      var date = String(list[j].date || "")
      if (date.indexOf(frame.prefix) !== 0) continue
      var day = Number(date.slice(frame.prefix.length)) - 1
      if (day >= 0 && day < frame.days) values[day] += Number(list[j].tokens || 0)
    }
    return values
  }

  function richMonthPrompts(p, frame) {
    var values = []
    for (var i = 0; i < frame.days; i++) values.push(0)
    var list = p && p.monthDays ? p.monthDays : []
    for (var j = 0; j < list.length; j++) {
      var date = String(list[j].date || "")
      if (date.indexOf(frame.prefix) !== 0) continue
      var day = Number(date.slice(frame.prefix.length)) - 1
      if (day >= 0 && day < frame.days) values[day] += Number(list[j].prompts || 0)
    }
    return values
  }

  function richDayTooltip(index) {
    if (!provider) return ""
    var frame = monthFrame()
    if (index < 0 || index > frame.today) return ""
    var date = new Date(frame.year, frame.month, index + 1)
    var head = (index === frame.today ? "Today" : ["Sun", "Mon", "Tue", "Wed", "Thu", "Fri", "Sat"][date.getDay()])
      + ", " + monthNames[frame.month] + " " + (index + 1)
    var toks = richMonthValues(provider, frame)[index]
    var prompts = richMonthPrompts(provider, frame)[index]
    var parts = [head, usage.formatTokenCount(toks) + " tokens"]
    if (prompts > 0) parts.push(prompts + (prompts === 1 ? " prompt" : " prompts"))
    var resets = richMonthResets(provider, frame)
    for (var r = 0; r < resets.length; r++) {
      if (resets[r].day !== index) continue
      var at = new Date(resets[r].ms)
      parts.push("reset" + (resets[r].ms > root.nowMs ? "s " : " ") + pad2(at.getHours()) + ":" + pad2(at.getMinutes()))
    }
    return parts.join(" · ")
  }

  function richModelBreakdown() {
    if (!provider || !provider.periods) return []
    var p = provider.periods[richPeriod] || (richPeriod === "window" ? provider.periods.today : null)
    var raw = p && p.byModel ? p.byModel : {}
    var byName = {}
    var grand = 0
    for (var id in raw) {
      var bucket = raw[id] || {}
      var name = usage.friendlyModelName(id)
      if (!byName[name]) byName[name] = { name: name, input: 0, output: 0, cache: 0, total: 0 }
      byName[name].input += Number(bucket.input || 0)
      byName[name].output += Number(bucket.output || 0)
      byName[name].cache += Number(bucket.cache || 0)
      byName[name].total += Number(bucket.total || 0)
      grand += Number(bucket.total || 0)
    }
    var out = []
    for (var k in byName) if (byName[k].total > 0) out.push(byName[k])
    out.sort(function(a, b) { return b.total - a.total })
    return out
  }

  function richModelTotals() {
    var rows = richModelBreakdown()
    var t = { input: 0, output: 0, cache: 0, total: 0 }
    for (var i = 0; i < rows.length; i++) {
      t.input += rows[i].input
      t.output += rows[i].output
      t.cache += rows[i].cache
      t.total += rows[i].total
    }
    return t
  }

  function paintRichPace(ctx, w, h, p) {
    ctx.reset()
    var active = richActivePace(p)
    var paceObj = active ? active.pace : null
    var win = active ? active.win : null
    if (!paceObj || !win) return
    var fs = Style.font.body
    var left = Style.space(42), right = Style.space(6), top = Style.space(18), bottom = Style.space(26)
    var pw = Math.max(1, w - left - right), ph = Math.max(1, h - top - bottom)
    function X(f) { return left + pw * root.clamp(f, 0, 1) }
    function Y(v) { return top + ph * (1 - root.clamp(v, 0, 1)) }

    ctx.font = canvasFont(false, fs)
    ctx.textBaseline = "middle"
    ctx.lineWidth = 1
    var grid = [[0, "0"], [0.25, "25%"], [0.5, "50%"], [0.75, "75%"], [1, "100%"]]
    for (var g = 0; g < grid.length; g++) {
      ctx.strokeStyle = css(root.foreground, grid[g][0] === 0 ? 0.2 : 0.1)
      if (grid[g][0] === 0) {
        ctx.beginPath(); ctx.moveTo(left, Y(0)); ctx.lineTo(left + pw, Y(0)); ctx.stroke()
      } else {
        dashLine(ctx, left, Y(grid[g][0]), left + pw, Y(grid[g][0]), 2, 3)
      }
      ctx.fillStyle = css(root.foreground, 0.4)
      ctx.textAlign = "right"
      ctx.fillText(grid[g][1], left - Style.space(6), Y(grid[g][0]))
    }

    ctx.strokeStyle = css(root.foreground, 0.32)
    dashLine(ctx, X(0), Y(0), X(1), Y(1), 4, 4)
    ctx.save()
    ctx.translate(X(0.62), Y(0.62))
    ctx.rotate(Math.atan2(-ph, pw))
    ctx.fillStyle = css(root.foreground, 0.45)
    ctx.textAlign = "center"
    ctx.fillText("linear pace", 0, fs * 0.9)
    ctx.restore()

    var color = root.geminiTint
    var ef = Number(paceObj.elapsedFraction || 0)
    var now = Number(win.percent || 0)
    var proj = Number(paceObj.projectedAtReset || 0)
    var pts = (paceObj.series || []).slice()
    if (pts.length === 0 || pts[0][0] > 0) pts.unshift([0, 0])
    pts.push([ef, now])

    ctx.strokeStyle = css(color)
    ctx.lineWidth = 3
    ctx.lineJoin = "round"
    ctx.lineCap = "round"
    ctx.beginPath()
    ctx.moveTo(X(pts[0][0]), Y(pts[0][1]))
    for (var k = 1; k < pts.length; k++) ctx.lineTo(X(pts[k][0]), Y(pts[k][1]))
    ctx.stroke()

    ctx.lineWidth = 2
    ctx.strokeStyle = css(color, 0.75)
    dashLine(ctx, X(ef), Y(now), X(1), Y(proj), 3, 4)

    ctx.fillStyle = css(color)
    ctx.strokeStyle = css(root.surface)
    ctx.lineWidth = 1.5
    ctx.beginPath()
    ctx.arc(X(ef), Y(now), Style.space(5.5), 0, Math.PI * 2)
    ctx.fill()
    ctx.stroke()

    ctx.font = canvasFont(true, fs)
    if (ef > 0.75) {
      ctx.textAlign = "right"
      ctx.fillText(pct(now), X(ef) - Style.space(10), root.clamp(Y(now), fs / 2, top + ph - fs / 2))
    } else {
      ctx.textAlign = "center"
      ctx.fillText(pct(now), X(ef), Math.max(fs / 2, Y(now) - Style.space(14)))
    }

    var py = root.clamp(Y(proj) - Style.space(12), fs / 2, top + ph - fs / 2)
    ctx.textAlign = "right"
    ctx.fillStyle = css(color)
    ctx.fillText("Gemini → ~" + pct(proj), X(1) - Style.space(2), py)

    ctx.font = canvasFont(false, fs)
    ctx.fillStyle = css(root.foreground, 0.4)
    ctx.textAlign = "left"
    ctx.fillText(paceObj.windowKind === "weekly" ? "week start" : "session start", X(0), h - fs / 2 - 1)
    ctx.textAlign = "right"
    ctx.fillText("reset", X(1), h - fs / 2 - 1)
  }

  function paintRichDays(ctx, w, h, p, hover) {
    ctx.reset()
    var fs = Style.font.caption
    var frame = monthFrame()
    var n = frame.days
    var last = frame.today
    var vals = richMonthValues(p, frame)

    var peak = 1
    for (var v = 0; v <= last; v++) peak = Math.max(peak, vals[v])

    ctx.font = canvasFont(false)
    var peakLabel = usage.formatTokenCount(peak)
    var left = Math.max(Style.space(30), ctx.measureText(peakLabel).width + Style.space(10))
    var right = Style.space(8), top = Style.space(10), bottom = Style.space(22)
    var pw = Math.max(1, w - left - right), ph = Math.max(1, h - top - bottom)
    function T(days) { return left + pw * root.clamp(days, 0, n) / n }
    function X(idx) { return T(idx + 0.5) }
    function Y(val) { return top + ph * (1 - val / peak) }

    for (var e = 0; e < n; e++) {
      var weekday = new Date(frame.year, frame.month, e + 1).getDay()
      if (weekday !== 0 && weekday !== 6) continue
      ctx.fillStyle = css(root.foreground, 0.035)
      ctx.fillRect(T(e), top, pw / n, ph)
    }

    ctx.textBaseline = "middle"
    ctx.lineWidth = 1
    ctx.strokeStyle = css(root.foreground, 0.16)
    ctx.beginPath(); ctx.moveTo(left, Y(0)); ctx.lineTo(left + pw, Y(0)); ctx.stroke()
    ctx.strokeStyle = css(root.foreground, 0.08)
    dashLine(ctx, left, Y(peak), left + pw, Y(peak), 2, 3)
    ctx.fillStyle = css(root.foreground, 0.4)
    ctx.textAlign = "right"
    ctx.fillText("0", left - Style.space(6), Y(0))
    ctx.fillText(peakLabel, left - Style.space(6), Y(peak))

    // Weekly reset markers, matching the Claude monthly chart.
    var resets = richMonthResets(p, frame)
    for (var k = 0; k < resets.length; k++) {
      var rx = T(resets[k].at)
      var ahead = resets[k].ms > root.nowMs
      ctx.strokeStyle = css(root.geminiTint, ahead ? 0.3 : 0.55)
      ctx.lineWidth = 1
      dashLine(ctx, rx, top, rx, Y(0), 2, 3)
      ctx.fillStyle = css(root.geminiTint, ahead ? 0.45 : 0.85)
      ctx.beginPath()
      ctx.moveTo(rx - Style.space(3.5), top - Style.space(6))
      ctx.lineTo(rx + Style.space(3.5), top - Style.space(6))
      ctx.lineTo(rx, top)
      ctx.closePath()
      ctx.fill()
    }

    if (hover >= 0) {
      ctx.strokeStyle = css(root.foreground, 0.28)
      ctx.lineWidth = 1
      ctx.beginPath(); ctx.moveTo(X(hover), top); ctx.lineTo(X(hover), Y(0)); ctx.stroke()
    }

    var color = root.geminiTint
    ctx.fillStyle = css(color, 0.14)
    ctx.beginPath()
    ctx.moveTo(X(0), Y(0))
    for (var i = 0; i <= last; i++) ctx.lineTo(X(i), Y(vals[i]))
    ctx.lineTo(X(last), Y(0))
    ctx.closePath()
    ctx.fill()

    ctx.strokeStyle = css(color)
    ctx.lineWidth = 2
    ctx.lineJoin = "round"
    ctx.lineCap = "round"
    ctx.beginPath()
    ctx.moveTo(X(0), Y(vals[0]))
    for (var q = 1; q <= last; q++) ctx.lineTo(X(q), Y(vals[q]))
    ctx.stroke()

    var marks = hover >= 0 && hover !== last ? [last, hover] : [last]
    for (var m = 0; m < marks.length; m++) {
      ctx.fillStyle = css(color)
      ctx.strokeStyle = css(root.surface)
      ctx.lineWidth = 1.5
      ctx.beginPath()
      ctx.arc(X(marks[m]), Y(vals[marks[m]]), Style.space(3), 0, Math.PI * 2)
      ctx.fill()
      ctx.stroke()
    }

    ctx.textAlign = "center"
    ctx.font = canvasFont(true)
    var todayHalf = ctx.measureText("Today").width / 2
    ctx.font = canvasFont(false)
    for (var t = 0; t < n; t++) {
      if (t === last || (t !== 0 && (t + 1) % 5 !== 0)) continue
      var label = String(t + 1)
      if (Math.abs(X(t) - X(last)) < todayHalf + ctx.measureText(label).width / 2 + Style.space(4)) continue
      ctx.fillStyle = css(root.foreground, 0.4)
      ctx.fillText(label, X(t), h - fs / 2 - 1)
    }
    ctx.font = canvasFont(true)
    ctx.fillStyle = css(root.foreground)
    ctx.textAlign = X(last) - todayHalf < left ? "left" : (X(last) + todayHalf > w ? "right" : "center")
    ctx.fillText("Today", ctx.textAlign === "left" ? left : (ctx.textAlign === "right" ? w : X(last)), h - fs / 2 - 1)

    return { left: left, width: pw, days: n, last: last }
  }

  // -------------------------------------------------------------- overview
  //
  // Landing summary across Claude accounts, Antigravity (Gemini), and any
  // other enabled agents. Clicking any card drills into that provider's
  // detailed dashboard.

  readonly property var overviewPeriodChoices: [
    { id: "today", label: "Today" },
    { id: "month", label: "Month" }
  ]
  property string overviewPeriod: "today"

  function overviewPeriodIndex() {
    for (var i = 0; i < overviewPeriodChoices.length; i++)
      if (overviewPeriodChoices[i].id === overviewPeriod) return i
    return 0
  }

  function cycleOverviewPeriod() {
    overviewPeriod = overviewPeriodChoices[(overviewPeriodIndex() + 1) % overviewPeriodChoices.length].id
  }

  function overviewTodayTokens() {
    var total = 0
    for (var i = 0; i < providers.length; i++)
      total += Number(providers[i].todayTotalTokens || 0)
    return total
  }

  function overviewOpenSessions() {
    var total = 0
    for (var i = 0; i < claudeAccounts.length; i++)
      total += Number(claudeAccounts[i].openSessions || 0)
    if (geminiProvider) total += Number(geminiProvider.openSessions || 0)
    return total
  }

  function overviewMeta() {
    var parts = []
    var today = overviewTodayTokens()
    parts.push(usage.formatTokenCount(today) + " tokens today")
    var open = overviewOpenSessions()
    if (open > 0) parts.push(open + " active")
    return parts.join(" · ")
  }

  function overviewAgeMs() {
    var newest = 0
    for (var i = 0; i < claudeAccounts.length; i++)
      newest = Math.max(newest, Number(claudeAccounts[i].limitsFetchedAtMs || 0))
    for (var j = 0; j < providers.length; j++)
      newest = Math.max(newest, Number(providers[j].limitsFetchedAt || 0))
    return newest
  }

  // Monthly daily series across every Claude account + Antigravity.
  function overviewDaySeries(frame) {
    var out = []
    for (var i = 0; i < claudeAccounts.length; i++) {
      out.push({
        name: claudeAccounts[i].name,
        color: accountColor(i),
        values: monthValues(claudeAccounts[i], frame)
      })
    }
    if (geminiProvider) {
      out.push({
        name: "Gemini",
        color: root.geminiTint,
        values: richMonthValues(geminiProvider, frame)
      })
    }
    return out
  }

  function overviewDayTooltip(index) {
    var frame = monthFrame()
    if (index < 0 || index > frame.today) return ""
    var date = new Date(frame.year, frame.month, index + 1)
    var head = (index === frame.today ? "Today" : ["Sun", "Mon", "Tue", "Wed", "Thu", "Fri", "Sat"][date.getDay()])
      + ", " + monthNames[frame.month] + " " + (index + 1)
    var series = overviewDaySeries(frame)
    var parts = [head]
    var sum = 0
    for (var i = 0; i < series.length; i++) {
      var val = series[i].values[index]
      sum += val
      if (val > 0 || series.length <= 3)
        parts.push(series[i].name + " " + usage.formatTokenCount(val))
    }
    if (series.length > 1) parts.push(usage.formatTokenCount(sum) + " total")
    return parts.join(" · ")
  }

  function paintOverviewDays(ctx, w, h, hover) {
    ctx.reset()
    var fs = Style.font.caption
    var frame = monthFrame()
    var n = frame.days
    var last = frame.today
    var series = overviewDaySeries(frame)

    var peak = 1
    for (var s = 0; s < series.length; s++) {
      for (var v = 0; v <= last; v++) peak = Math.max(peak, series[s].values[v])
    }

    ctx.font = canvasFont(false)
    var peakLabel = usage.formatTokenCount(peak)
    var left = Math.max(Style.space(30), ctx.measureText(peakLabel).width + Style.space(10))
    var right = Style.space(8), top = Style.space(10), bottom = Style.space(22)
    var pw = Math.max(1, w - left - right), ph = Math.max(1, h - top - bottom)
    function T(days) { return left + pw * root.clamp(days, 0, n) / n }
    function X(idx) { return T(idx + 0.5) }
    function Y(val) { return top + ph * (1 - val / peak) }

    for (var e = 0; e < n; e++) {
      var weekday = new Date(frame.year, frame.month, e + 1).getDay()
      if (weekday !== 0 && weekday !== 6) continue
      ctx.fillStyle = css(root.foreground, 0.035)
      ctx.fillRect(T(e), top, pw / n, ph)
    }

    ctx.textBaseline = "middle"
    ctx.lineWidth = 1
    ctx.strokeStyle = css(root.foreground, 0.16)
    ctx.beginPath(); ctx.moveTo(left, Y(0)); ctx.lineTo(left + pw, Y(0)); ctx.stroke()
    ctx.strokeStyle = css(root.foreground, 0.08)
    dashLine(ctx, left, Y(peak), left + pw, Y(peak), 2, 3)
    ctx.fillStyle = css(root.foreground, 0.4)
    ctx.textAlign = "right"
    ctx.fillText("0", left - Style.space(6), Y(0))
    ctx.fillText(peakLabel, left - Style.space(6), Y(peak))

    if (hover >= 0) {
      ctx.strokeStyle = css(root.foreground, 0.28)
      ctx.lineWidth = 1
      ctx.beginPath(); ctx.moveTo(X(hover), top); ctx.lineTo(X(hover), Y(0)); ctx.stroke()
    }

    for (var i = 0; i < series.length; i++) {
      var color = series[i].color
      var vals = series[i].values
      ctx.fillStyle = css(color, 0.11)
      ctx.beginPath()
      ctx.moveTo(X(0), Y(0))
      for (var p = 0; p <= last; p++) ctx.lineTo(X(p), Y(vals[p]))
      ctx.lineTo(X(last), Y(0))
      ctx.closePath()
      ctx.fill()

      ctx.strokeStyle = css(color)
      ctx.lineWidth = 2
      ctx.lineJoin = "round"
      ctx.lineCap = "round"
      ctx.beginPath()
      ctx.moveTo(X(0), Y(vals[0]))
      for (var q = 1; q <= last; q++) ctx.lineTo(X(q), Y(vals[q]))
      ctx.stroke()

      var marks = hover >= 0 && hover !== last ? [last, hover] : [last]
      for (var m = 0; m < marks.length; m++) {
        ctx.fillStyle = css(color)
        ctx.strokeStyle = css(root.surface)
        ctx.lineWidth = 1.5
        ctx.beginPath()
        ctx.arc(X(marks[m]), Y(vals[marks[m]]), Style.space(3), 0, Math.PI * 2)
        ctx.fill()
        ctx.stroke()
      }
    }

    ctx.textAlign = "center"
    ctx.font = canvasFont(true)
    var todayHalf = ctx.measureText("Today").width / 2
    ctx.font = canvasFont(false)
    for (var t = 0; t < n; t++) {
      if (t === last || (t !== 0 && (t + 1) % 5 !== 0)) continue
      var label = String(t + 1)
      if (Math.abs(X(t) - X(last)) < todayHalf + ctx.measureText(label).width / 2 + Style.space(4)) continue
      ctx.fillStyle = css(root.foreground, 0.4)
      ctx.fillText(label, X(t), h - fs / 2 - 1)
    }
    ctx.font = canvasFont(true)
    ctx.fillStyle = css(root.foreground)
    ctx.textAlign = X(last) - todayHalf < left ? "left" : (X(last) + todayHalf > w ? "right" : "center")
    ctx.fillText("Today", ctx.textAlign === "left" ? left : (ctx.textAlign === "right" ? w : X(last)), h - fs / 2 - 1)

    return { left: left, width: pw, days: n, last: last }
  }

  // Unified model breakdown across all providers for Today or Month.
  function overviewModels() {
    var rows = []
    var byKey = {}

    function push(providerId, providerLabel, tint, modelId, tokens) {
      var val = Number(tokens || 0)
      if (!(val > 0)) return
      var name = usage.friendlyModelName(modelId)
      var key = providerId + ":" + name
      if (!byKey[key]) {
        byKey[key] = {
          providerId: providerId,
          providerLabel: providerLabel,
          tint: tint,
          name: name,
          total: 0
        }
      }
      byKey[key].total += val
    }

    if (accountsProvider) {
      if (overviewPeriod === "today") {
        var cToday = accountsProvider.todayTokensByModel || {}
        for (var cid in cToday) push("claude", "Claude", root.accent, cid, cToday[cid])
      } else {
        for (var a = 0; a < claudeAccounts.length; a++) {
          var mp = accountPeriod(claudeAccounts[a], "month")
          var byM = mp && mp.byModel ? mp.byModel : {}
          for (var mid in byM) push("claude", "Claude", root.accent, mid, byM[mid])
        }
      }
    }

    if (geminiProvider && geminiProvider.periods) {
      var gp = geminiProvider.periods[overviewPeriod]
      var gRaw = gp && gp.byModel ? gp.byModel : {}
      for (var gid in gRaw) push(geminiProvider.providerId, "Gemini", root.geminiTint, gid, (gRaw[gid] || {}).total)
    }

    for (var i = 0; i < otherProviders.length; i++) {
      var op = otherProviders[i]
      if (overviewPeriod === "today") {
        var oToday = op.todayTokensByModel || {}
        for (var oid in oToday) push(op.providerId, shortProviderName(op.providerName), root.dim, oid, oToday[oid])
      } else {
        var oAll = op.modelUsage || {}
        for (var om in oAll) {
          var b = oAll[om] || {}
          push(op.providerId, shortProviderName(op.providerName), root.dim, om,
            Number(b.inputTokens || 0) + Number(b.outputTokens || 0)
            + Number(b.cacheReadInputTokens || 0) + Number(b.cacheCreationInputTokens || 0))
        }
      }
    }

    for (var k in byKey) rows.push(byKey[k])
    rows.sort(function(x, y) { return y.total - x.total })
    return rows.slice(0, 8)
  }

  function overviewModelGrandTotal() {
    var rows = overviewModels()
    var sum = 0
    for (var i = 0; i < rows.length; i++) sum += rows[i].total
    return sum
  }

  function selectNav(index) {
    if (navTabs.length === 0) return
    var wrapped = ((index % navTabs.length) + navTabs.length) % navTabs.length
    selectedProviderId = navTabs[wrapped].id
  }

  function openProviderDetail(providerId) {
    if (!providerId) return
    selectedProviderId = providerId
    if (panelFlick) panelFlick.contentY = 0
  }

  function selectProvider(index) {
    if (providers.length === 0) return
    var wrapped = ((index % providers.length) + providers.length) % providers.length
    selectedProviderId = providers[wrapped].providerId
  }

  function refreshNow() {
    usage.refreshAll(true)
  }

  function launchAgent() {
    if (root.bar) root.bar.run("omarchy-agent --pick")
    root.close()
  }

  // ---------------------------------------------------------------- limits
  //
  // Both providers report the same two shapes: a short rolling session window
  // and a long weekly one. Everything below normalizes them into one record so
  // the meters and the hero speak a single language.

  // Claude spells its windows out ("Session (5-hour)"), Codex abbreviates
  // them ("5h window", "30m window"). Both have to land on the same record.
  function windowIsLong(text) {
    return text.indexOf("week") >= 0 || text.indexOf("7-day") >= 0 || text.indexOf("seven") >= 0
      || text.indexOf("month") >= 0 || text.indexOf("30-day") >= 0
  }

  function windowSpanMs(label) {
    var text = String(label || "").toLowerCase()
    if (text.indexOf("month") >= 0 || text.indexOf("30-day") >= 0) return 30 * 24 * 3600 * 1000
    if (windowIsLong(text)) return 7 * 24 * 3600 * 1000
    var hours = text.match(/(\d+)\s*-?\s*h(?:our)?\b/)
    if (hours) return Number(hours[1]) * 3600 * 1000
    var minutes = text.match(/(\d+)\s*-?\s*m(?:in(?:ute)?s?)?\b/)
    if (minutes) return Number(minutes[1]) * 60 * 1000
    return 0
  }

  function windowTitle(label) {
    var text = String(label || "").toLowerCase()
    if (text.indexOf("month") >= 0) return "Monthly"
    if (windowIsLong(text)) return "Weekly"
    if (text.indexOf("session") >= 0 || windowSpanMs(label) > 0) return "Session"
    var plain = String(label || "").replace(/\s*\(.*\)\s*/, "").trim()
    return plain === "" ? "Limit" : plain
  }

  // A collector that already knows which window a limit belongs to says so,
  // and that beats reading it back out of the label: a model-scoped limit is
  // titled after its model, and a name like "Opus 5 (1M context)" would parse
  // as a one-minute window.
  function limitWindow(label, percent, resetAt, title) {
    return {
      title: String(title || "") !== "" ? String(title) : windowTitle(label),
      percent: Number(percent),
      resetAt: String(resetAt || "")
    }
  }

  function limitWindows(p) {
    if (!p) return []
    var out = []
    var list = p.limits || []
    for (var i = 0; i < list.length; i++) {
      var entry = list[i] || {}
      var percent = Number(entry.percent)
      if (percent >= 0) out.push(limitWindow(entry.label, percent, entry.resetsAt, entry.title))
    }
    return out
  }

  // The window that decides how much room is left — the fullest one, since
  // that is what stops the next prompt.
  function bindingWindow(p) {
    var windows = limitWindows(p)
    var best = null
    for (var i = 0; i < windows.length; i++) {
      if (!best || windows[i].percent > best.percent) best = windows[i]
    }
    return best
  }

  function resetMsFor(w) {
    if (!w || w.resetAt === "") return -1
    var ms = new Date(w.resetAt).getTime()
    return isFinite(ms) ? ms - root.nowMs : -1
  }

  function formatDuration(ms) {
    if (!(ms > 0)) return "now"
    var minutes = Math.floor(ms / 60000)
    var hours = Math.floor(minutes / 60)
    var days = Math.floor(hours / 24)
    if (days > 0) return days + "d " + (hours % 24) + "h"
    if (hours > 0) return hours + "h " + (minutes % 60) + "m"
    return Math.max(1, minutes) + "m"
  }

  // ---------------------------------------------------------------- balance
  //
  // Prepaid agents report a credit ledger instead of rate-limit windows: the
  // record's balance object carries remaining, funded, and spent amounts.

  function currencyPrefix(currency) {
    var code = String(currency || "USD").toUpperCase()
    if (code === "USD") return "$"
    if (code === "EUR") return "€"
    if (code === "GBP") return "£"
    return code + " "
  }

  function formatMoney(value, currency) {
    var amount = Number(value)
    if (!isFinite(amount)) amount = 0
    return currencyPrefix(currency) + amount.toFixed(2)
  }

  function balanceDetailText(b) {
    if (!b || !(b.funded > 0)) return ""
    var text = formatMoney(b.spent, b.currency) + " spent of " + formatMoney(b.funded, b.currency) + " funded"
    if (b.estimated) text += " · estimated"
    return text
  }

  // ---------------------------------------------------------------- content

  // The plan you pay for, under the name of the tool it pays for. Limits live
  // in their own section; the hero just says what this is.
  function heroMeta(p) {
    if (!p) return ""
    if (String(p.usageStatusText || "") !== "") return p.usageStatusText
    var tier = String(p.tierLabel || "")
    if (tier === "") return "Subscription"
    return tier.charAt(0).toUpperCase() + tier.slice(1)
  }

  // Local calendar date, recomputed from nowMs so a panel left open across
  // midnight moves the "Today" row with the clock.
  function todayDate() {
    var now = new Date(root.nowMs)
    return now.getFullYear()
      + "-" + String(now.getMonth() + 1).padStart(2, "0")
      + "-" + String(now.getDate()).padStart(2, "0")
  }

  function dayName(date) {
    var parsed = new Date(String(date || "") + "T00:00:00")
    if (isNaN(parsed.getTime())) return String(date || "")
    return ["Sun", "Mon", "Tue", "Wed", "Thu", "Fri", "Sat"][parsed.getDay()]
  }

  function dayLabel(date, today) {
    if (today) return "Today"
    return dayName(date)
  }

  function dayTooltip(day, today) {
    if (!day) return ""
    var parsed = new Date(String(day.date) + "T00:00:00")
    var label = isNaN(parsed.getTime())
      ? String(day.date)
      : dayName(day.date) + " " + (parsed.getMonth() + 1) + "/" + parsed.getDate()
    var text = label + " · " + usage.formatTokenCount(Number(day.messageCount || 0)) + " tokens"
    // Prompt and session counts only exist for today, so they ride along here
    // instead of taking a section of their own. Billing-API agents never
    // count prompts, and "0 prompts" would read as a quiet day, not a gap.
    if (today && provider && provider.hasPromptStats !== false)
      text += " · " + Number(provider.todayPrompts || 0) + " prompts · "
        + Number(provider.todaySessions || 0) + " sessions"
    return text
  }

  function weekPeak(p) {
    var days = p ? (p.recentDays || []) : []
    var peak = 0
    for (var i = 0; i < days.length; i++) peak = Math.max(peak, Number(days[i].messageCount || 0))
    return peak
  }

  function modelRows(p) {
    var usageByModel = p ? (p.modelUsage || {}) : {}
    var rows = []
    for (var id in usageByModel) {
      var bucket = usageByModel[id] || {}
      var input = Number(bucket.inputTokens || 0)
      var output = Number(bucket.outputTokens || 0)
      var cacheRead = Number(bucket.cacheReadInputTokens || 0)
      var cacheWrite = Number(bucket.cacheCreationInputTokens || 0)
      rows.push({
        name: usage.friendlyModelName(id),
        total: input + output + cacheRead + cacheWrite,
        input: input,
        output: output,
        cacheRead: cacheRead,
        cacheWrite: cacheWrite
      })
    }
    rows.sort(function(a, b) { return b.total - a.total })
    return rows.slice(0, 4)
  }

  // Tokens per model inside each account's span for the selected period, one
  // column per account plus the total, busiest model first. Models too small
  // to read at this scale drop out of the rows but still count in the totals.
  function periodModels(index) {
    var p = accountPeriod(accounts[index], period)
    var raw = p ? (p.byModel || {}) : {}
    var out = {}
    for (var id in raw) {
      var name = usage.friendlyModelName(id)
      out[name] = (out[name] || 0) + Number(raw[id] || 0)
    }
    return out
  }

  function modelBreakdown() {
    var byModel = {}
    var grand = 0
    for (var i = 0; i < accounts.length; i++) {
      var models = periodModels(i)
      for (var name in models) {
        if (!byModel[name]) {
          byModel[name] = { name: name, total: 0, perAccount: [] }
          for (var k = 0; k < accounts.length; k++) byModel[name].perAccount.push(0)
        }
        byModel[name].perAccount[i] += models[name]
        byModel[name].total += models[name]
        grand += models[name]
      }
    }
    var out = []
    for (var id in byModel) if (byModel[id].total >= grand * 0.001) out.push(byModel[id])
    out.sort(function(a, b) { return b.total - a.total })
    return out
  }

  function accountTokenTotal(index) {
    var models = periodModels(index)
    var sum = 0
    for (var name in models) sum += models[name]
    return sum
  }

  function modelTooltip(row) {
    if (!row) return ""
    return "In " + usage.formatTokenCount(row.input)
      + " · out " + usage.formatTokenCount(row.output)
      + " · cache read " + usage.formatTokenCount(row.cacheRead)
      + " · cache write " + usage.formatTokenCount(row.cacheWrite)
  }

  // Only speaks up when the numbers cover more than this machine.
  function footerText() {
    if (usage.syncStatusText !== "") return usage.syncStatusText
    if (provider && provider.syncEnabled && provider.syncDeviceCount > 0)
      return "Merged from " + provider.syncDeviceCount + " device" + (provider.syncDeviceCount === 1 ? "" : "s")
    return ""
  }

  // Agents that ship a white mark carry an `assets/<id>-light.svg` twin for
  // light surfaces; marks that work on both (Claude's brand-orange) ship one
  // file. The luminance check decides which candidate to try first.
  function colorChannelLuminance(value) {
    var channel = Number(value)
    if (!isFinite(channel)) return 0
    return channel <= 0.03928 ? channel / 12.92 : Math.pow((channel + 0.055) / 1.055, 2.4)
  }

  function colorLuminance(color) {
    return 0.2126 * colorChannelLuminance(color.r)
      + 0.7152 * colorChannelLuminance(color.g)
      + 0.0722 * colorChannelLuminance(color.b)
  }

  // Marks resolve by convention: plugin assets first, then Omarchy's stock
  // agents assets so every built-in collector gets its brand mark.
  function iconCandidatesForProvider(p, surfaceColor) {
    if (!p) return []
    var light = colorLuminance(surfaceColor || Color.background) >= 0.5
    var omarchyAssets = "file://" + (Quickshell.env("OMARCHY_PATH") || "/usr/share/omarchy") + "/shell/plugins/agents/assets/"
    var candidates = []
    if (light) candidates.push(Qt.resolvedUrl("assets/" + p.providerId + "-light.svg"))
    candidates.push(Qt.resolvedUrl("assets/" + p.providerId + ".svg"))
    if (light) candidates.push(omarchyAssets + p.providerId + "-light.svg")
    candidates.push(omarchyAssets + p.providerId + ".svg")
    return candidates
  }

  // Nothing to report, nothing in the bar: Bar.qml collapses a slot whose item
  // is invisible, so the icon appears the moment the first scan finds usage and
  // stays away entirely on a machine that has never run either CLI.
  visible: providers.length > 0
  implicitWidth: button.implicitWidth
  implicitHeight: button.implicitHeight

  onSelectedProviderIdChanged: if (panelFlick) panelFlick.contentY = 0
  onOpenedChanged: if (opened) {
    cursorActive = false
    nowMs = Date.now()
    if (providers.length > 1) selectedProviderId = "overview"
    else if (providers.length === 1) selectedProviderId = providers[0].providerId
    if (panelFlick) panelFlick.contentY = 0
    usage.refreshLimits()
    Qt.callLater(function() { keyCatcher.forceActiveFocus() })
  }

  Main {
    id: usage
    settings: root.settings
  }

  // Cheap enough to keep running: it only re-evaluates text bindings, and a
  // stale "resets in 2h" on a panel that is open is worse than a timer.
  Timer {
    interval: 30000
    running: root.opened
    repeat: true
    onTriggered: root.nowMs = Date.now()
  }

  IpcHandler {
    target: root.ipcTarget
    function open(): void { root.open() }
    function close(): void { root.close() }
    function show(): void { root.open() }
    function hide(): void { root.close() }
    function toggle(): void { root.toggle() }
    function refresh(): string { root.refreshNow(); return "ok" }
    function next(): string { root.selectNav(root.navIndex + 1); return "ok" }
  }

  BarIconButton {
    id: button
    anchors.fill: parent
    bar: root.bar
    text: "󰚩"
    active: root.alarming
    onPressed: function(buttonCode) {
      if (buttonCode === Qt.RightButton) {
        if (root.launchTarget) root.launchAccount(root.launchTarget)
        else root.launchAgent()
      }
      else if (buttonCode === Qt.MiddleButton) root.selectNav(root.navIndex + 1)
      else root.toggle()
    }
  }

  KeyboardPanel {
    id: panel
    anchorItem: button
    owner: root
    bar: root.bar
    open: root.opened
    focusTarget: keyCatcher
    // Keep a consistent 560px dashboard width across every tab whenever
    // multiple providers are enabled, so the top tab bar never wraps or jumps.
    contentWidth: panel.fittedContentWidth(Style.space((root.isDashboard || root.providers.length > 1) ? 560 : 380))
    // Taller than the control panels on purpose: this one is a dashboard, and
    // the whole point is reading limits and history without scrolling.
    contentHeight: panel.fittedContentHeight(column.implicitHeight, root.isDashboard ? undefined : Style.space(640))

    PanelKeyCatcher {
      id: keyCatcher
      anchors.fill: parent

      onMoveRequested: function(dx, dy) {
        if (dx !== 0) {
          root.cursorActive = true
          root.selectNav(root.navIndex + dx)
        }
        if (dy !== 0)
          panelFlick.contentY = root.clamp(panelFlick.contentY + dy * Style.space(56), 0,
                                           Math.max(0, panelFlick.contentHeight - panelFlick.height))
      }
      onActivateRequested: root.refreshNow()
      onCloseRequested: {
        if (!root.isOverview && root.providers.length > 1) root.selectedProviderId = "overview"
        else root.close()
      }
      onTabRequested: function(direction) { root.switchPanel(direction) }
      onTextKey: function(t) {
        if (t === "r" || t === "R") root.refreshNow()
        else if ((t === "p" || t === "P") && root.isOverview) root.cycleOverviewPeriod()
        else if ((t === "p" || t === "P") && root.isClaude) root.cyclePeriod()
        else if ((t === "p" || t === "P") && root.isRich) root.cycleRichPeriod()
      }

      Flickable {
        id: panelFlick
        anchors.fill: parent
        contentWidth: width
        contentHeight: column.implicitHeight
        clip: true
        boundsBehavior: Flickable.StopAtBounds
        flickableDirection: Flickable.VerticalFlick
        interactive: contentHeight > height
        ScrollBar.vertical: ScrollBar { policy: ScrollBar.AsNeeded }

        Column {
          id: column
          width: panelFlick.width
          spacing: Style.space(12)

          // ---------- Provider switcher ----------
          // Lives on its own row above the hero so 3+ providers never squeeze
          // or overlap the provider mark, title, and plan label.
          ProviderSwitch {
            width: parent.width
          }

          // ---------- Hero: provider mark · name · plan ----------
          PanelHero {
            id: hero
            visible: root.isOverview || !!root.provider
            width: parent.width
            title: root.isOverview ? "Agents" : (root.provider ? root.provider.providerName : "")
            meta: root.isOverview ? root.overviewMeta() : root.heroMeta(root.provider)
            foreground: root.foreground
            fontFamily: root.fontFamily
            trailingControl: Component {
              Rectangle {
                visible: !root.isOverview && root.providers.length > 1
                implicitWidth: backLabel.implicitWidth + Style.space(16)
                implicitHeight: backLabel.implicitHeight + Style.space(8)
                radius: Math.max(Style.cornerRadius, Style.space(4))
                color: backMouse.containsMouse ? root.alpha(root.foreground, 0.14) : root.alpha(root.foreground, 0.06)
                border.width: 1
                border.color: root.alpha(root.foreground, backMouse.containsMouse ? 0.35 : 0.18)

                Text {
                  id: backLabel
                  anchors.centerIn: parent
                  textFormat: Text.PlainText
                  text: "← Overview"
                  color: backMouse.containsMouse ? root.foreground : root.dim
                  font.family: root.fontFamily
                  font.pixelSize: Style.font.caption
                  font.bold: true
                }

                MouseArea {
                  id: backMouse
                  anchors.fill: parent
                  hoverEnabled: true
                  cursorShape: Qt.PointingHandCursor
                  onClicked: root.selectedProviderId = "overview"
                }
              }
            }

            iconComponent: Component {
              Item {
                id: heroMark
                property var candidates: root.isOverview ? [] : root.iconCandidatesForProvider(root.provider, root.surface)
                // Provider objects are rebuilt on every refresh, which churns the
                // array's identity without changing its content. Restart the fallback
                // walk only when the URLs change: re-pointing source at a URL whose
                // load already failed emits no statusChanged, so an identity-only
                // reset would strand the walker on a missing -light twin.
                property string candidatesKey: candidates.join("\n")
                property int candidateIndex: 0
                onCandidatesKeyChanged: candidateIndex = 0

                width: Style.font.display
                height: Style.font.display

                Image {
                  id: heroMarkImage
                  anchors.fill: parent
                  source: heroMark.candidateIndex < heroMark.candidates.length ? heroMark.candidates[heroMark.candidateIndex] : ""
                  sourceSize.width: Style.font.display * 2
                  sourceSize.height: Style.font.display * 2
                  fillMode: Image.PreserveAspectFit
                  // Advancing source from inside its own status change trips the
                  // binding-loop detector; defer the step one tick.
                  onStatusChanged: if (status === Image.Error && heroMark.candidateIndex < heroMark.candidates.length)
                    Qt.callLater(function() { heroMark.candidateIndex++ })
                }

                Text {
                  textFormat: Text.PlainText
                  anchors.centerIn: parent
                  visible: heroMarkImage.status !== Image.Ready
                  text: button.text
                  color: root.foreground
                  font.family: root.fontFamily
                  font.pixelSize: Style.font.display
                }
              }
            }
          }

          Text {
            visible: root.providers.length === 0
            width: parent.width
            topPadding: Style.space(24)
            text: "No AI coding subscriptions found.\nAgents show up here once you've used them."
            color: root.dim
            font.family: root.fontFamily
            font.pixelSize: Style.font.body
            horizontalAlignment: Text.AlignHCenter
            wrapMode: Text.WordWrap
          }

          // ---------- Overview: Claude + Gemini + all models at a glance ----------
          Column {
            id: overviewView
            visible: root.isOverview
            width: parent.width
            spacing: Style.space(12)

            // Full-width horizontal cards (1 per row) for Claude accounts
            Column {
              id: ovClaudeList
              visible: root.claudeAccounts.length > 0
              width: parent.width
              spacing: Style.space(8)

              Repeater {
                model: root.claudeAccounts

                Rectangle {
                  id: ovClaudeCard
                  required property var modelData
                  required property int index
                  readonly property color tint: root.accountColor(index)
                  readonly property bool rec: !!root.accountsProvider && modelData.id === root.accountsProvider.recommended
                  readonly property int sessions: Number(modelData.openSessions || 0)
                  readonly property var weekly: modelData.weekly || null
                  readonly property var paceObj: modelData.pace || null
                  readonly property bool has5h: root.sessionStarted(modelData)

                  width: ovClaudeList.width
                  implicitHeight: ovClaudeRow.implicitHeight + Style.space(22)
                  radius: Math.max(Style.cornerRadius, Style.space(7))
                  color: ovClaudeMouse.containsMouse
                    ? root.alpha(tint, 0.13)
                    : (rec ? root.alpha(tint, 0.07) : root.alpha(root.foreground, 0.03))
                  border.width: 1
                  border.color: ovClaudeMouse.containsMouse
                    ? tint
                    : (rec ? root.alpha(tint, 0.85) : root.alpha(root.foreground, 0.14))

                  MouseArea {
                    id: ovClaudeMouse
                    anchors.fill: parent
                    hoverEnabled: true
                    cursorShape: Qt.PointingHandCursor
                    onClicked: root.openProviderDetail(root.accountsProvider ? root.accountsProvider.providerId : "claude")
                  }

                  Row {
                    id: ovClaudeRow
                    anchors.left: parent.left
                    anchors.right: parent.right
                    anchors.verticalCenter: parent.verticalCenter
                    anchors.leftMargin: Style.space(12)
                    anchors.rightMargin: Style.space(14)
                    spacing: Style.space(14)

                    // Left: spacious 104px ring with crisp inner padding
                    Item {
                      width: Style.space(104)
                      height: Style.space(104)
                      anchors.verticalCenter: parent.verticalCenter

                      Ring {
                        id: ovCRing
                        anchors.fill: parent
                        strokeWidth: Style.space(7)
                        free: ovClaudeCard.weekly ? 1 - ovClaudeCard.weekly.percent : -1
                        expected: ovClaudeCard.paceObj ? 1 - ovClaudeCard.paceObj.elapsedFraction : -1
                        tint: ovClaudeCard.tint
                      }

                      Column {
                        anchors.centerIn: ovCRing
                        spacing: Style.space(1)
                        Text {
                          anchors.horizontalCenter: parent.horizontalCenter
                          textFormat: Text.PlainText
                          text: ovClaudeCard.weekly ? root.pct(1 - ovClaudeCard.weekly.percent) : "—"
                          color: ovClaudeCard.weekly && ovClaudeCard.weekly.percent >= 0.9 ? root.urgent : root.foreground
                          font.family: root.fontFamily
                          font.pixelSize: Style.font.title
                          font.bold: true
                        }
                        Text {
                          anchors.horizontalCenter: parent.horizontalCenter
                          textFormat: Text.PlainText
                          text: "week left"
                          color: root.dim
                          font.family: root.fontFamily
                          font.pixelSize: Style.font.caption
                        }
                      }
                    }

                    // Right: title + 5h session bar + 4 spacious metric columns
                    Column {
                      width: parent.width - Style.space(118)
                      anchors.verticalCenter: parent.verticalCenter
                      spacing: Style.space(8)

                      Item {
                        width: parent.width
                        implicitHeight: Math.max(ovCName.implicitHeight, ovCBadge.implicitHeight)

                        Row {
                          id: ovCName
                          anchors.left: parent.left
                          anchors.verticalCenter: parent.verticalCenter
                          spacing: Style.space(7)

                          Rectangle {
                            anchors.verticalCenter: parent.verticalCenter
                            width: Style.space(7)
                            height: width
                            radius: width / 2
                            color: ovClaudeCard.tint
                          }

                          Text {
                            textFormat: Text.PlainText
                            text: "Claude · " + ovClaudeCard.modelData.name
                            color: root.foreground
                            font.family: root.fontFamily
                            font.pixelSize: Style.font.subtitle
                            font.bold: true
                          }

                          Text {
                            visible: String(ovClaudeCard.modelData.tierLabel || "") !== ""
                            anchors.verticalCenter: parent.verticalCenter
                            textFormat: Text.PlainText
                            text: String(ovClaudeCard.modelData.tierLabel || "").toUpperCase()
                            color: root.faint
                            font.family: root.fontFamily
                            font.pixelSize: Style.font.caption
                            font.bold: true
                            font.letterSpacing: 0.6
                          }
                        }

                        Row {
                          id: ovCBadge
                          anchors.right: parent.right
                          anchors.verticalCenter: parent.verticalCenter
                          spacing: Style.space(7)

                          Text {
                            visible: ovClaudeCard.sessions > 0
                            anchors.verticalCenter: parent.verticalCenter
                            textFormat: Text.PlainText
                            text: "● " + ovClaudeCard.sessions + (ovClaudeCard.sessions === 1 ? " SESSION" : " SESSIONS")
                            color: root.secondary
                            font.family: root.fontFamily
                            font.pixelSize: Style.font.caption
                            font.bold: true
                            font.letterSpacing: 0.6
                          }

                          Text {
                            visible: ovClaudeCard.rec
                            anchors.verticalCenter: parent.verticalCenter
                            textFormat: Text.PlainText
                            text: "USE"
                            color: root.accent
                            font.family: root.fontFamily
                            font.pixelSize: Style.font.caption
                            font.bold: true
                            font.letterSpacing: 0.8
                          }

                          Text {
                            anchors.verticalCenter: parent.verticalCenter
                            textFormat: Text.PlainText
                            text: "›"
                            color: ovClaudeMouse.containsMouse ? root.foreground : root.dim
                            font.family: root.fontFamily
                            font.pixelSize: Style.font.subtitle
                          }
                        }
                      }

                      Column {
                        visible: !!ovClaudeCard.weekly
                        width: parent.width
                        spacing: Style.space(2)

                        FactRow {
                          label: "7d weekly"
                          value: ovClaudeCard.weekly
                            ? root.pct(ovClaudeCard.weekly.percent) + " · " + root.pct(1 - ovClaudeCard.weekly.percent) + " left"
                            : ""
                          valueColor: ovClaudeCard.weekly && ovClaudeCard.weekly.percent >= 0.9 ? root.urgent : root.dim
                        }

                        PaceBar {
                          width: parent.width
                          value: ovClaudeCard.weekly ? ovClaudeCard.weekly.percent : 0
                          mark: ovClaudeCard.paceObj ? ovClaudeCard.paceObj.elapsedFraction : -1
                          alarming: ovClaudeCard.weekly ? ovClaudeCard.weekly.percent >= 0.9 : false
                        }
                      }

                      Column {
                        visible: !!ovClaudeCard.modelData.session
                        width: parent.width
                        spacing: Style.space(2)

                        FactRow {
                          label: "5h session"
                          value: !ovClaudeCard.modelData.session ? ""
                            : (ovClaudeCard.has5h
                              ? root.pct(ovClaudeCard.modelData.session.percent)
                                + " · " + root.formatDuration(root.msUntil(ovClaudeCard.modelData.session.resetsAt)) + " left"
                                + " (resets " + root.clockLabel(ovClaudeCard.modelData.session.resetsAt) + ")"
                              : "idle · 5h fresh")
                          valueColor: ovClaudeCard.modelData.session && ovClaudeCard.modelData.session.percent >= 0.9 ? root.urgent : root.dim
                        }

                        PaceBar {
                          width: parent.width
                          value: ovClaudeCard.modelData.session ? ovClaudeCard.modelData.session.percent : 0
                          mark: ovClaudeCard.has5h ? ovClaudeCard.modelData.session.elapsedFraction : -1
                          alarming: ovClaudeCard.modelData.session ? ovClaudeCard.modelData.session.percent >= 0.9 : false
                        }
                      }

                      Repeater {
                        model: root.accountScopedLimits(ovClaudeCard.modelData)

                        Column {
                          required property var modelData
                          width: parent.width
                          spacing: Style.space(2)

                          FactRow {
                            label: String(modelData.model || modelData.title) + " weekly"
                            value: root.pct(modelData.percent) + " · " + root.pct(1 - modelData.percent) + " left"
                            valueColor: modelData.percent >= 0.9 ? root.urgent : root.dim
                          }

                          PaceBar {
                            width: parent.width
                            value: Number(modelData.percent || 0)
                            mark: ovClaudeCard.paceObj ? ovClaudeCard.paceObj.elapsedFraction : -1
                            alarming: Number(modelData.percent || 0) >= 0.9
                          }
                        }
                      }

                      Row {
                        width: parent.width
                        readonly property real colW: width / 4

                        OverviewStat {
                          width: parent.colW
                          label: "7D RESET"
                          value: ovClaudeCard.weekly ? root.whenLabel(ovClaudeCard.weekly.resetsAt) : "—"
                          sub: ovClaudeCard.weekly ? root.formatDuration(root.msUntil(ovClaudeCard.weekly.resetsAt)) + " left" : ""
                        }

                        OverviewStat {
                          width: parent.colW
                          label: ovClaudeCard.rec ? "BUDGET" : "ON PACE"
                          value: !ovClaudeCard.paceObj ? "—"
                            : (ovClaudeCard.rec
                              ? "~" + root.pct(ovClaudeCard.paceObj.dailyBudget) + "/d"
                              : "~" + root.pct(ovClaudeCard.paceObj.projectedAtReset))
                          valueColor: !ovClaudeCard.paceObj ? root.foreground
                            : (!ovClaudeCard.rec && ovClaudeCard.paceObj.projectedAtReset >= 0.9 ? root.urgent : ovClaudeCard.tint)
                          sub: ovClaudeCard.paceObj ? (ovClaudeCard.rec ? "per day" : "at reset") : ""
                        }

                        OverviewStat {
                          width: parent.colW
                          label: "TODAY"
                          value: usage.formatTokenCount(Number(ovClaudeCard.modelData.todayTotalTokens || 0))
                          sub: "tokens"
                        }

                        OverviewStat {
                          width: parent.colW
                          label: "WINDOW"
                          value: usage.formatTokenCount(Number(ovClaudeCard.modelData.tokensInWindow || 0))
                          sub: "this week"
                        }
                      }
                    }
                  }
                }
              }
            }

            // Full-width horizontal card for Antigravity (Gemini)
            Rectangle {
              id: ovGeminiCard
              visible: !!root.geminiProvider
              readonly property var gp: root.geminiProvider
              readonly property var win: root.richPrimaryWindow(gp)
              readonly property var paceObj: gp ? gp.pace : null
              readonly property bool isWeekly: !!gp && !!gp.weekly
              readonly property int sessions: gp ? Number(gp.openSessions || 0) : 0
              readonly property var tpList: gp ? (gp.thirdPartyLimits || []) : []
              readonly property var tpSession: {
                for (var i = 0; i < tpList.length; i++) if (tpList[i].kind === "session") return tpList[i]
                return null
              }
              readonly property var tpWeekly: {
                for (var i = 0; i < tpList.length; i++) if (tpList[i].kind === "weekly") return tpList[i]
                return null
              }

              width: parent.width
              implicitHeight: ovGeminiRow.implicitHeight + Style.space(22)
              radius: Math.max(Style.cornerRadius, Style.space(7))
              color: ovGeminiMouse.containsMouse
                ? root.alpha(root.geminiTint, 0.13)
                : root.alpha(root.geminiTint, 0.06)
              border.width: 1
              border.color: ovGeminiMouse.containsMouse
                ? root.geminiTint
                : root.alpha(root.geminiTint, 0.65)

              MouseArea {
                id: ovGeminiMouse
                anchors.fill: parent
                hoverEnabled: true
                cursorShape: Qt.PointingHandCursor
                onClicked: if (root.geminiProvider) root.openProviderDetail(root.geminiProvider.providerId)
              }

              Row {
                id: ovGeminiRow
                anchors.left: parent.left
                anchors.right: parent.right
                anchors.verticalCenter: parent.verticalCenter
                anchors.leftMargin: Style.space(12)
                anchors.rightMargin: Style.space(14)
                spacing: Style.space(14)

                // Left: spacious 104px ring
                Item {
                  width: Style.space(104)
                  height: Style.space(104)
                  anchors.verticalCenter: parent.verticalCenter

                  Ring {
                    id: ovGRing
                    anchors.fill: parent
                    strokeWidth: Style.space(7)
                    free: ovGeminiCard.win ? 1 - ovGeminiCard.win.percent : -1
                    expected: ovGeminiCard.paceObj ? 1 - ovGeminiCard.paceObj.elapsedFraction : -1
                    tint: root.geminiTint
                  }

                  Column {
                    anchors.centerIn: ovGRing
                    spacing: Style.space(1)
                    Text {
                      anchors.horizontalCenter: parent.horizontalCenter
                      textFormat: Text.PlainText
                      text: ovGeminiCard.win ? root.pct(1 - ovGeminiCard.win.percent) : "—"
                      color: ovGeminiCard.win && ovGeminiCard.win.percent >= 0.9 ? root.urgent : root.foreground
                      font.family: root.fontFamily
                      font.pixelSize: Style.font.title
                      font.bold: true
                    }
                    Text {
                      anchors.horizontalCenter: parent.horizontalCenter
                      textFormat: Text.PlainText
                      text: ovGeminiCard.isWeekly ? "week left" : "5h left"
                      color: root.dim
                      font.family: root.fontFamily
                      font.pixelSize: Style.font.caption
                    }
                  }
                }

                // Right: title + 3P allowance bar + 4 spacious metric columns
                Column {
                  width: parent.width - Style.space(118)
                  anchors.verticalCenter: parent.verticalCenter
                  spacing: Style.space(8)

                  Item {
                    width: parent.width
                    implicitHeight: Math.max(ovGName.implicitHeight, ovGBadge.implicitHeight)

                    Row {
                      id: ovGName
                      anchors.left: parent.left
                      anchors.verticalCenter: parent.verticalCenter
                      spacing: Style.space(7)

                      Rectangle {
                        anchors.verticalCenter: parent.verticalCenter
                        width: Style.space(7)
                        height: width
                        radius: width / 2
                        color: root.geminiTint
                      }

                      Text {
                        textFormat: Text.PlainText
                        text: "Gemini · Antigravity"
                        color: root.foreground
                        font.family: root.fontFamily
                        font.pixelSize: Style.font.subtitle
                        font.bold: true
                      }

                      Text {
                        visible: !!ovGeminiCard.gp && String(ovGeminiCard.gp.tierLabel || "") !== ""
                        anchors.verticalCenter: parent.verticalCenter
                        textFormat: Text.PlainText
                        text: ovGeminiCard.gp ? String(ovGeminiCard.gp.tierLabel || "").toUpperCase() : ""
                        color: root.faint
                        font.family: root.fontFamily
                        font.pixelSize: Style.font.caption
                        font.bold: true
                        font.letterSpacing: 0.6
                      }
                    }

                    Row {
                      id: ovGBadge
                      anchors.right: parent.right
                      anchors.verticalCenter: parent.verticalCenter
                      spacing: Style.space(7)

                      Text {
                        visible: ovGeminiCard.sessions > 0
                        anchors.verticalCenter: parent.verticalCenter
                        textFormat: Text.PlainText
                        text: "● " + ovGeminiCard.sessions + (ovGeminiCard.sessions === 1 ? " SESSION" : " SESSIONS")
                        color: root.geminiTint
                        font.family: root.fontFamily
                        font.pixelSize: Style.font.caption
                        font.bold: true
                        font.letterSpacing: 0.6
                      }

                      Text {
                        anchors.verticalCenter: parent.verticalCenter
                        textFormat: Text.PlainText
                        text: "›"
                        color: ovGeminiMouse.containsMouse ? root.foreground : root.dim
                        font.family: root.fontFamily
                        font.pixelSize: Style.font.subtitle
                      }
                    }
                  }

                  Column {
                    visible: ovGeminiCard.isWeekly
                    width: parent.width
                    spacing: Style.space(2)

                    FactRow {
                      label: "7d weekly"
                      value: ovGeminiCard.gp && ovGeminiCard.gp.weekly
                        ? root.pct(ovGeminiCard.gp.weekly.percent) + " · " + root.pct(1 - ovGeminiCard.gp.weekly.percent) + " left"
                        : ""
                      valueColor: ovGeminiCard.gp && ovGeminiCard.gp.weekly && ovGeminiCard.gp.weekly.percent >= 0.9 ? root.urgent : root.dim
                    }

                    PaceBar {
                      width: parent.width
                      value: ovGeminiCard.gp && ovGeminiCard.gp.weekly ? ovGeminiCard.gp.weekly.percent : 0
                      mark: ovGeminiCard.gp && ovGeminiCard.gp.weekly ? ovGeminiCard.gp.weekly.elapsedFraction : -1
                      alarming: ovGeminiCard.gp && ovGeminiCard.gp.weekly ? ovGeminiCard.gp.weekly.percent >= 0.9 : false
                    }
                  }

                  Column {
                    visible: ovGeminiCard.isWeekly && !!ovGeminiCard.gp && !!ovGeminiCard.gp.session
                    width: parent.width
                    spacing: Style.space(2)

                    FactRow {
                      label: "5h session"
                      value: {
                        var s = ovGeminiCard.gp ? ovGeminiCard.gp.session : null
                        if (!s) return ""
                        if (s.idle || !s.resetsAt) return "idle · 5h fresh"
                        return root.pct(s.percent)
                          + " · " + root.formatDuration(root.msUntil(s.resetsAt)) + " left"
                          + " (resets " + root.clockLabel(s.resetsAt) + ")"
                      }
                      valueColor: ovGeminiCard.gp && ovGeminiCard.gp.session && ovGeminiCard.gp.session.percent >= 0.9 ? root.urgent : root.dim
                    }

                    PaceBar {
                      width: parent.width
                      value: ovGeminiCard.gp && ovGeminiCard.gp.session ? ovGeminiCard.gp.session.percent : 0
                      mark: ovGeminiCard.gp && ovGeminiCard.gp.session && !ovGeminiCard.gp.session.idle && ovGeminiCard.gp.session.resetsAt
                        ? ovGeminiCard.gp.session.elapsedFraction : -1
                      alarming: ovGeminiCard.gp && ovGeminiCard.gp.session ? ovGeminiCard.gp.session.percent >= 0.9 : false
                    }
                  }

                  Column {
                    visible: !!ovGeminiCard.tpSession || !!ovGeminiCard.tpWeekly
                    width: parent.width
                    spacing: Style.space(2)

                    FactRow {
                      label: "Claude/GPT 3P"
                      value: {
                        var parts = []
                        if (ovGeminiCard.tpSession) {
                          if (ovGeminiCard.tpSession.idle || !ovGeminiCard.tpSession.resetsAt) {
                            parts.push("5h fresh")
                          } else {
                            var sRem = root.msUntil(ovGeminiCard.tpSession.resetsAt)
                            parts.push("5h " + root.pct(ovGeminiCard.tpSession.percent)
                              + (sRem > 0 ? " (" + root.formatDuration(sRem) + ")" : ""))
                          }
                        }
                        if (ovGeminiCard.tpWeekly) {
                          var wRem = ovGeminiCard.tpWeekly.resetsAt ? root.msUntil(ovGeminiCard.tpWeekly.resetsAt) : -1
                          parts.push("7d " + root.pct(ovGeminiCard.tpWeekly.percent)
                            + (wRem > 0 ? " (" + root.formatDuration(wRem) + ")" : ""))
                        }
                        return parts.join(" · ")
                      }
                      valueColor: root.dim
                    }

                    PaceBar {
                      width: parent.width
                      value: Math.max(
                        ovGeminiCard.tpSession ? ovGeminiCard.tpSession.percent : 0,
                        ovGeminiCard.tpWeekly ? ovGeminiCard.tpWeekly.percent : 0
                      )
                      mark: ovGeminiCard.tpWeekly && ovGeminiCard.tpWeekly.elapsedFraction >= 0
                        ? ovGeminiCard.tpWeekly.elapsedFraction : -1
                      alarming: value >= 0.9
                    }
                  }

                  Row {
                    width: parent.width
                    readonly property real colW: width / 4

                    OverviewStat {
                      width: parent.colW
                      label: ovGeminiCard.isWeekly ? "7D RESET" : "5H RESET"
                      value: ovGeminiCard.win && ovGeminiCard.win.resetsAt
                        ? (ovGeminiCard.isWeekly ? root.whenLabel(ovGeminiCard.win.resetsAt) : root.clockLabel(ovGeminiCard.win.resetsAt))
                        : "—"
                      sub: ovGeminiCard.win && ovGeminiCard.win.resetsAt
                        ? root.formatDuration(root.msUntil(ovGeminiCard.win.resetsAt)) + " left"
                        : ""
                    }

                    OverviewStat {
                      width: parent.colW
                      label: "ON PACE"
                      value: ovGeminiCard.paceObj ? "~" + root.pct(ovGeminiCard.paceObj.projectedAtReset) : "—"
                      valueColor: ovGeminiCard.paceObj && ovGeminiCard.paceObj.projectedAtReset >= 0.9 ? root.urgent : root.geminiTint
                      sub: ovGeminiCard.paceObj ? "at reset" : ""
                    }

                    OverviewStat {
                      width: parent.colW
                      label: "TODAY"
                      value: ovGeminiCard.gp ? usage.formatTokenCount(ovGeminiCard.gp.todayTotalTokens) : "0"
                      sub: ovGeminiCard.gp ? (ovGeminiCard.gp.todayPrompts + " prompts") : ""
                    }

                    OverviewStat {
                      width: parent.colW
                      label: ovGeminiCard.isWeekly ? "WINDOW" : "MONTH"
                      value: ovGeminiCard.gp
                        ? usage.formatTokenCount(ovGeminiCard.isWeekly ? ovGeminiCard.gp.tokensInWindow : ovGeminiCard.gp.tokensInMonth)
                        : "0"
                      sub: ovGeminiCard.isWeekly
                        ? "this week"
                        : (ovGeminiCard.gp ? (ovGeminiCard.gp.totalSessions + " sessions") : "")
                    }
                  }
                }
              }
            }

            // Compact horizontal strip for any other enabled agents (Copilot, OpenRouter, etc.)
            Grid {
              id: ovOtherGrid
              visible: root.otherProviders.length > 0
              width: parent.width
              columns: Math.min(2, root.otherProviders.length)
              columnSpacing: Style.space(8)
              rowSpacing: Style.space(8)
              readonly property real cellWidth: (width - columnSpacing * (columns - 1)) / columns

              Repeater {
                model: root.otherProviders

                Rectangle {
                  id: ovOtherRow
                  required property var modelData
                  readonly property var topLimit: root.bindingWindow(modelData)
                  readonly property var bal: modelData.balance || null

                  width: ovOtherGrid.cellWidth
                  implicitHeight: ovOtherRowCol.implicitHeight + Style.space(16)
                  radius: Math.max(Style.cornerRadius, Style.space(6))
                  color: ovOtherMouse.containsMouse ? root.alpha(root.foreground, 0.08) : root.alpha(root.foreground, 0.03)
                  border.width: 1
                  border.color: ovOtherMouse.containsMouse ? root.alpha(root.foreground, 0.30) : root.alpha(root.foreground, 0.12)

                  MouseArea {
                    id: ovOtherMouse
                    anchors.fill: parent
                    hoverEnabled: true
                    cursorShape: Qt.PointingHandCursor
                    onClicked: root.openProviderDetail(ovOtherRow.modelData.providerId)
                  }

                  Column {
                    id: ovOtherRowCol
                    anchors.left: parent.left
                    anchors.right: parent.right
                    anchors.verticalCenter: parent.verticalCenter
                    anchors.leftMargin: Style.space(10)
                    anchors.rightMargin: Style.space(10)
                    spacing: Style.space(5)

                    Item {
                      width: parent.width
                      implicitHeight: Math.max(ovOName.implicitHeight, ovOVal.implicitHeight)

                      Text {
                        id: ovOName
                        anchors.left: parent.left
                        anchors.verticalCenter: parent.verticalCenter
                        textFormat: Text.PlainText
                        text: root.shortProviderName(ovOtherRow.modelData.providerName)
                          + (ovOtherRow.modelData.tierLabel ? " · " + ovOtherRow.modelData.tierLabel : "")
                        color: root.foreground
                        font.family: root.fontFamily
                        font.pixelSize: Style.font.bodySmall
                        font.bold: true
                      }

                      Text {
                        id: ovOVal
                        anchors.right: parent.right
                        anchors.verticalCenter: parent.verticalCenter
                        textFormat: Text.PlainText
                        text: {
                          if (ovOtherRow.topLimit) {
                            var rem = root.resetMsFor(ovOtherRow.topLimit)
                            return root.pct(ovOtherRow.topLimit.percent)
                              + (rem > 0 ? " · " + root.formatDuration(rem) + " left" : "")
                              + " ›"
                          }
                          if (ovOtherRow.bal) return root.formatMoney(ovOtherRow.bal.remaining, ovOtherRow.bal.currency) + " ›"
                          return usage.formatTokenCount(ovOtherRow.modelData.todayTotalTokens) + " ›"
                        }
                        color: ovOtherRow.topLimit && ovOtherRow.topLimit.percent >= 0.9 ? root.urgent : root.dim
                        font.family: root.fontFamily
                        font.pixelSize: Style.font.bodySmall
                        font.bold: true
                      }
                    }

                    PaceBar {
                      visible: !!ovOtherRow.topLimit
                      width: parent.width
                      value: ovOtherRow.topLimit ? ovOtherRow.topLimit.percent : 0
                      alarming: ovOtherRow.topLimit ? ovOtherRow.topLimit.percent >= 0.9 : false
                    }
                  }
                }
              }
            }

            PanelSeparator { foreground: root.foreground }

            Item {
              width: parent.width
              implicitHeight: Math.max(ovTokensHeader.implicitHeight, ovLegendRow.implicitHeight)

              PanelSectionHeader {
                id: ovTokensHeader
                anchors.left: parent.left
                anchors.verticalCenter: parent.verticalCenter
                text: "TOKENS BY DAY · " + root.monthLongNames[new Date(root.nowMs).getMonth()].toUpperCase()
                foreground: root.foreground
                fontFamily: root.fontFamily
              }

              Row {
                id: ovLegendRow
                anchors.right: parent.right
                anchors.verticalCenter: parent.verticalCenter
                spacing: Style.space(10)

                Repeater {
                  model: root.claudeAccounts

                  Row {
                    required property var modelData
                    required property int index
                    spacing: Style.space(4)

                    Rectangle {
                      anchors.verticalCenter: parent.verticalCenter
                      width: Style.space(12)
                      height: Math.max(2, Style.space(2))
                      color: root.accountColor(index)
                    }

                    Text {
                      textFormat: Text.PlainText
                      text: modelData.name
                      color: root.dim
                      font.family: root.fontFamily
                      font.pixelSize: Style.font.caption
                    }
                  }
                }

                Row {
                  visible: !!root.geminiProvider
                  spacing: Style.space(4)

                  Rectangle {
                    anchors.verticalCenter: parent.verticalCenter
                    width: Style.space(12)
                    height: Math.max(2, Style.space(2))
                    color: root.geminiTint
                  }

                  Text {
                    textFormat: Text.PlainText
                    text: "Gemini"
                    color: root.dim
                    font.family: root.fontFamily
                    font.pixelSize: Style.font.caption
                  }
                }
              }
            }

            Canvas {
              id: ovDayChart
              width: parent.width
              height: Style.space(145)
              property int rev: usage.dataRevision
              property string today: root.todayDate()
              property int hoverDay: -1
              property var layout: null
              onRevChanged: requestPaint()
              onTodayChanged: requestPaint()
              onHoverDayChanged: requestPaint()
              onWidthChanged: requestPaint()
              onVisibleChanged: if (visible) requestPaint()
              onPaint: layout = root.paintOverviewDays(getContext("2d"), width, height, hoverDay)

              function dayAt(x) {
                if (!layout) return -1
                return root.clamp(Math.floor((x - layout.left) / layout.width * layout.days), 0, layout.last)
              }

              MouseArea {
                id: ovDayHover
                anchors.fill: parent
                hoverEnabled: true
                acceptedButtons: Qt.NoButton
                onPositionChanged: function(mouse) { ovDayChart.hoverDay = ovDayChart.dayAt(mouse.x) }
                onExited: ovDayChart.hoverDay = -1
              }

              PanelToolTip {
                visible: ovDayHover.containsMouse && ovDayChart.hoverDay >= 0
                delay: 0
                x: root.clamp(ovDayHover.mouseX - width / 2, 0, Math.max(0, ovDayChart.width - width))
                y: -height - Style.space(6)
                text: root.overviewDayTooltip(ovDayChart.hoverDay)
                fontFamily: root.fontFamily
              }
            }

            PanelSeparator { foreground: root.foreground }

            Item {
              width: parent.width
              implicitHeight: Math.max(ovModelsHeader.implicitHeight, ovPeriodSwitch.implicitHeight)

              PanelSectionHeader {
                id: ovModelsHeader
                anchors.left: parent.left
                anchors.verticalCenter: parent.verticalCenter
                text: "TOKENS BY MODEL · ALL AGENTS"
                foreground: root.foreground
                fontFamily: root.fontFamily
              }

              SegmentSwitch {
                id: ovPeriodSwitch
                anchors.right: parent.right
                anchors.verticalCenter: parent.verticalCenter
                labels: root.overviewPeriodChoices.map(function(choice) { return choice.label })
                current: root.overviewPeriodIndex()
                onPicked: function(index) { root.overviewPeriod = root.overviewPeriodChoices[index].id }
              }
            }

            Column {
              id: ovModelList
              width: parent.width
              spacing: Style.space(4)

              readonly property var rows: root.overviewModels()
              readonly property real peak: rows.length > 0 ? Math.max(1, rows[0].total) : 1
              readonly property real grand: root.overviewModelGrandTotal()

              Text {
                visible: ovModelList.rows.length === 0
                width: parent.width
                textFormat: Text.PlainText
                text: "No tokens recorded in this period."
                color: root.faint
                font.family: root.fontFamily
                font.pixelSize: Style.font.bodySmall
              }

              Repeater {
                model: ovModelList.rows

                Rectangle {
                  id: ovModelRow
                  required property var modelData
                  width: ovModelList.width
                  implicitHeight: ovModelName.implicitHeight + Style.space(10)
                  radius: Style.cornerRadius
                  color: ovModelMouse.containsMouse ? root.alpha(modelData.tint, 0.14) : root.alpha(root.foreground, 0.04)

                  Rectangle {
                    anchors.left: parent.left
                    anchors.top: parent.top
                    anchors.bottom: parent.bottom
                    width: parent.width * root.clamp(ovModelRow.modelData.total / ovModelList.peak, 0, 1)
                    radius: Style.cornerRadius
                    color: root.alpha(ovModelRow.modelData.tint, 0.14)
                  }

                  Row {
                    anchors.left: parent.left
                    anchors.leftMargin: Style.space(8)
                    anchors.right: ovModelTokens.left
                    anchors.rightMargin: Style.space(8)
                    anchors.verticalCenter: parent.verticalCenter
                    spacing: Style.space(7)

                    Rectangle {
                      anchors.verticalCenter: parent.verticalCenter
                      width: Style.space(6)
                      height: width
                      radius: width / 2
                      color: ovModelRow.modelData.tint
                    }

                    Text {
                      id: ovModelName
                      textFormat: Text.PlainText
                      text: ovModelRow.modelData.name
                      color: root.foreground
                      font.family: root.fontFamily
                      font.pixelSize: Style.font.bodySmall
                      elide: Text.ElideRight
                    }

                    Text {
                      anchors.verticalCenter: parent.verticalCenter
                      textFormat: Text.PlainText
                      text: ovModelRow.modelData.providerLabel
                      color: root.faint
                      font.family: root.fontFamily
                      font.pixelSize: Style.font.caption
                    }
                  }

                  Text {
                    id: ovModelTokens
                    anchors.right: parent.right
                    anchors.rightMargin: Style.space(8)
                    anchors.verticalCenter: parent.verticalCenter
                    textFormat: Text.PlainText
                    text: usage.formatTokenCount(ovModelRow.modelData.total)
                    color: root.foreground
                    font.family: root.fontFamily
                    font.pixelSize: Style.font.bodySmall
                    font.bold: true
                  }

                  MouseArea {
                    id: ovModelMouse
                    anchors.fill: parent
                    hoverEnabled: true
                    cursorShape: Qt.PointingHandCursor
                    onClicked: root.openProviderDetail(ovModelRow.modelData.providerId)
                  }
                }
              }

              Item {
                visible: ovModelList.rows.length > 0
                width: parent.width
                implicitHeight: ovTotalLabel.implicitHeight + Style.space(4)

                Text {
                  id: ovTotalLabel
                  anchors.left: parent.left
                  anchors.leftMargin: Style.space(8)
                  anchors.bottom: parent.bottom
                  textFormat: Text.PlainText
                  text: "All models"
                  color: root.dim
                  font.family: root.fontFamily
                  font.pixelSize: Style.font.bodySmall
                }

                Text {
                  anchors.right: parent.right
                  anchors.rightMargin: Style.space(8)
                  anchors.bottom: parent.bottom
                  textFormat: Text.PlainText
                  text: usage.formatTokenCount(ovModelList.grand)
                  color: root.accent
                  font.family: root.fontFamily
                  font.pixelSize: Style.font.bodySmall
                  font.bold: true
                }
              }
            }

            Text {
              width: parent.width
              horizontalAlignment: Text.AlignRight
              textFormat: Text.PlainText
              text: root.ageText(root.overviewAgeMs()) + " · click a card for details · p period · r refresh"
              color: root.faint
              font.family: root.fontFamily
              font.pixelSize: Style.font.caption
            }
          }

          // ---------- Status ----------
          BorderSurface {
            visible: !!root.provider && String(root.provider.usageStatusText || "") !== ""
            width: parent.width
            implicitHeight: statusText.implicitHeight + Style.spacing.xl * 2
            color: root.alpha(root.urgent, 0.10)
            borderSpec: Border.flat(root.alpha(root.urgent, 0.35), 1)
            radius: Style.cornerRadius

            Text {
              id: statusText
              textFormat: Text.PlainText
              anchors.left: parent.left
              anchors.right: parent.right
              anchors.verticalCenter: parent.verticalCenter
              anchors.leftMargin: Style.space(12)
              anchors.rightMargin: Style.space(12)
              text: root.provider ? String(root.provider.authHelpText || "") : ""
              color: root.dim
              font.family: root.fontFamily
              font.pixelSize: Style.font.caption
              wrapMode: Text.WordWrap
            }
          }

          // ---------- Accounts: decision first ----------
          Column {
            id: claudeView
            visible: root.isClaude
            width: parent.width
            spacing: Style.space(12)

            Column {
              width: parent.width
              spacing: Style.space(4)

              PanelSectionHeader {
                text: "NOW"
                foreground: root.foreground
                fontFamily: root.fontFamily
              }

              Text {
                width: parent.width
                textFormat: Text.StyledText
                text: root.provider && root.provider.allExhausted
                  ? "<font color='" + root.urgent + "'>Everything above 90%</font>"
                  : "Use <font color='" + root.accent + "'>"
                    + root.escapeHtml(root.recommendedAccount ? root.recommendedAccount.name : "—") + "</font>"
                color: root.foreground
                font.family: root.fontFamily
                font.pixelSize: Style.font.display
                font.bold: true
                elide: Text.ElideRight
              }

              Text {
                visible: text !== ""
                width: parent.width
                textFormat: Text.PlainText
                text: root.reasonText()
                color: Qt.lighter(root.dim, 1.3)
                font.family: root.fontFamily
                font.pixelSize: Style.font.bodySmall
                wrapMode: Text.WordWrap
                lineHeight: 1.15
              }
            }

            Column {
              id: tileGrid
              width: parent.width
              spacing: Style.space(8)

              Repeater {
                model: root.accounts

                AccountTile {
                  required property var modelData
                  width: tileGrid.width
                  account: modelData
                }
              }
            }

            Text {
              width: parent.width
              textFormat: Text.PlainText
              text: {
                var hasS = root.hasAnyClaudeSession()
                var hasM = root.hasAnyClaudeScoped()
                if (hasS && hasM) return "ring: week left · bars: 7d weekly, 5h session & model weekly · dot and tick: linear pace"
                if (hasS) return "ring: week left · bars: 7d weekly & 5h session · dot and tick: where linear pace would put you"
                if (hasM) return "ring: week left · bars: 7d weekly & model weekly · dot and tick: where linear pace would put you"
                return "ring: week left · bar: 7d weekly used · dot and tick: where linear pace would put you"
              }
              color: root.faint
              font.family: root.fontFamily
              font.pixelSize: Style.font.caption
              wrapMode: Text.WordWrap
            }

            PanelSeparator { foreground: root.foreground }

            PanelSectionHeader {
              text: "PACE THIS WINDOW"
              foreground: root.foreground
              fontFamily: root.fontFamily
            }

            Canvas {
              id: paceChart
              width: parent.width
              height: Style.space(280)
              property var series: root.accounts
              onSeriesChanged: requestPaint()
              onWidthChanged: requestPaint()
              onVisibleChanged: if (visible) requestPaint()
              onPaint: root.paintPace(getContext("2d"), width, height, series)
            }

            Text {
              width: parent.width
              textFormat: Text.PlainText
              text: "below the diagonal leaves headroom · above runs dry before the reset · dashed is the projection · each account on its own window"
              color: root.faint
              font.family: root.fontFamily
              font.pixelSize: Style.font.caption
              wrapMode: Text.WordWrap
            }

            PanelSeparator { foreground: root.foreground }

            Item {
              width: parent.width
              implicitHeight: Math.max(tokensHeader.implicitHeight, legendRow.implicitHeight)

              PanelSectionHeader {
                id: tokensHeader
                anchors.left: parent.left
                anchors.verticalCenter: parent.verticalCenter
                text: "TOKENS BY DAY · " + root.monthLongNames[new Date(root.nowMs).getMonth()].toUpperCase()
                foreground: root.foreground
                fontFamily: root.fontFamily
              }

              Row {
                id: legendRow
                anchors.right: parent.right
                anchors.verticalCenter: parent.verticalCenter
                spacing: Style.space(12)

                Repeater {
                  model: root.accounts

                  Row {
                    required property var modelData
                    required property int index
                    spacing: Style.space(5)

                    Rectangle {
                      anchors.verticalCenter: parent.verticalCenter
                      width: Style.space(14)
                      height: Math.max(2, Style.space(2))
                      color: root.accountColor(index)
                    }

                    Text {
                      textFormat: Text.PlainText
                      text: modelData.name
                      color: root.dim
                      font.family: root.fontFamily
                      font.pixelSize: Style.font.caption
                    }
                  }
                }
              }
            }

            Canvas {
              id: dayChart
              width: parent.width
              height: Style.space(150)
              property var series: root.accounts
              property string today: root.todayDate()
              property int hoverDay: -1
              property var layout: null
              onSeriesChanged: requestPaint()
              onTodayChanged: requestPaint()
              onHoverDayChanged: requestPaint()
              onWidthChanged: requestPaint()
              onVisibleChanged: if (visible) requestPaint()
              onPaint: layout = root.paintDays(getContext("2d"), width, height, series, hoverDay)

              function dayAt(x) {
                if (!layout) return -1
                return root.clamp(Math.floor((x - layout.left) / layout.width * layout.days), 0, layout.last)
              }

              MouseArea {
                id: dayChartHover
                anchors.fill: parent
                hoverEnabled: true
                acceptedButtons: Qt.NoButton
                onPositionChanged: function(mouse) { dayChart.hoverDay = dayChart.dayAt(mouse.x) }
                onExited: dayChart.hoverDay = -1
              }

              PanelToolTip {
                visible: dayChartHover.containsMouse && dayChart.hoverDay >= 0
                delay: 0
                x: root.clamp(dayChartHover.mouseX - width / 2, 0, Math.max(0, dayChart.width - width))
                y: -height - Style.space(6)
                text: root.monthDayTooltip(dayChart.hoverDay)
                fontFamily: root.fontFamily
              }
            }

            Text {
              width: parent.width
              textFormat: Text.PlainText
              text: "▾ dashed: weekly resets, faint ones still ahead · shaded: weekends · hover a day for its numbers"
              color: root.faint
              font.family: root.fontFamily
              font.pixelSize: Style.font.caption
              wrapMode: Text.WordWrap
            }

            PanelSeparator { foreground: root.foreground }

            Item {
              width: parent.width
              implicitHeight: Math.max(modelsHeader.implicitHeight, periodSwitch.implicitHeight)

              PanelSectionHeader {
                id: modelsHeader
                anchors.left: parent.left
                anchors.verticalCenter: parent.verticalCenter
                text: "TOKENS BY MODEL"
                foreground: root.foreground
                fontFamily: root.fontFamily
              }

              SegmentSwitch {
                id: periodSwitch
                anchors.right: parent.right
                anchors.verticalCenter: parent.verticalCenter
                labels: root.periodChoices.map(function(choice) { return choice.label })
                current: root.periodIndex()
                onPicked: function(index) { root.period = root.periodChoices[index].id }
              }
            }

            ModelTable {
              width: parent.width
              rows: root.modelBreakdown()
            }

            Flow {
              visible: false
              width: parent.width
              spacing: Style.space(6)

              Repeater {
                model: root.scopedChips()

                Chip {
                  required property var modelData
                  value: modelData
                  muted: true
                }
              }
            }

            Text {
              width: parent.width
              horizontalAlignment: Text.AlignRight
              textFormat: Text.PlainText
              text: root.ageText(root.limitsAgeMs()) + " · p period · r refresh"
              color: root.faint
              font.family: root.fontFamily
              font.pixelSize: Style.font.caption
            }
          }

          // ---------- Rich single-provider dashboard (Antigravity) ----------
          Column {
            id: richView
            visible: root.isRich
            width: parent.width
            spacing: Style.space(12)

            readonly property var primaryWin: root.richPrimaryWindow(root.provider)
            readonly property var weeklyWin: root.provider ? root.provider.weekly : null
            readonly property var sessionWin: root.provider ? root.provider.session : null
            readonly property var paceObj: root.provider ? root.provider.pace : null
            readonly property var sessionPaceObj: root.provider ? root.provider.sessionPace : null
            readonly property var activePace: root.richActivePace(root.provider)
            readonly property bool isWeekly: !!weeklyWin
            readonly property bool hasBothWindows: !!weeklyWin && !!sessionWin
            readonly property var thirdParty: root.provider ? (root.provider.thirdPartyLimits || []) : []
            readonly property var tpSession: {
              for (var i = 0; i < thirdParty.length; i++) if (thirdParty[i].kind === "session") return thirdParty[i]
              return null
            }
            readonly property var tpWeekly: {
              for (var i = 0; i < thirdParty.length; i++) if (thirdParty[i].kind === "weekly") return thirdParty[i]
              return null
            }

            Column {
              id: richCards
              width: parent.width
              spacing: Style.space(8)

              // Row 1: Gemini primary quota horizontal card (7d weekly + 5h session)
              Rectangle {
                width: richCards.width
                implicitHeight: geminiRow.implicitHeight + Style.space(22)
                radius: Math.max(Style.cornerRadius, Style.space(7))
                color: root.alpha(root.geminiTint, 0.06)
                border.width: 1
                border.color: root.alpha(root.geminiTint, 0.75)

                Row {
                  id: geminiRow
                  anchors.left: parent.left
                  anchors.right: parent.right
                  anchors.verticalCenter: parent.verticalCenter
                  anchors.leftMargin: Style.space(12)
                  anchors.rightMargin: Style.space(14)
                  spacing: Style.space(14)

                  Item {
                    width: Style.space(104)
                    height: Style.space(104)
                    anchors.verticalCenter: parent.verticalCenter

                    Ring {
                      id: richRing
                      anchors.fill: parent
                      strokeWidth: Style.space(7)
                      free: richView.primaryWin ? 1 - richView.primaryWin.percent : -1
                      expected: richView.paceObj ? 1 - richView.paceObj.elapsedFraction : -1
                      tint: root.geminiTint
                    }

                    Column {
                      anchors.centerIn: richRing
                      spacing: Style.space(1)

                      Text {
                        anchors.horizontalCenter: parent.horizontalCenter
                        textFormat: Text.PlainText
                        text: richView.primaryWin ? root.pct(1 - richView.primaryWin.percent) : "—"
                        color: richView.primaryWin && richView.primaryWin.percent >= 0.9 ? root.urgent : root.foreground
                        font.family: root.fontFamily
                        font.pixelSize: Style.font.title
                        font.bold: true
                      }

                      Text {
                        anchors.horizontalCenter: parent.horizontalCenter
                        textFormat: Text.PlainText
                        text: richView.primaryWin ? (richView.isWeekly ? "week left" : "5h left") : "no limits"
                        color: root.dim
                        font.family: root.fontFamily
                        font.pixelSize: Style.font.caption
                      }
                    }
                  }

                  Column {
                    width: parent.width - Style.space(118)
                    anchors.verticalCenter: parent.verticalCenter
                    spacing: Style.space(8)

                    Item {
                      width: parent.width
                      implicitHeight: Math.max(geminiTitleRow.implicitHeight, geminiBadge.implicitHeight)

                      Row {
                        id: geminiTitleRow
                        anchors.left: parent.left
                        anchors.verticalCenter: parent.verticalCenter
                        spacing: Style.space(7)

                        Rectangle {
                          anchors.verticalCenter: parent.verticalCenter
                          width: Style.space(7)
                          height: width
                          radius: width / 2
                          color: root.geminiTint
                        }

                        Text {
                          textFormat: Text.PlainText
                          text: "Gemini"
                          color: root.foreground
                          font.family: root.fontFamily
                          font.pixelSize: Style.font.subtitle
                          font.bold: true
                        }

                        Text {
                          visible: !!root.provider && String(root.provider.tokenSource || "") !== ""
                          anchors.verticalCenter: parent.verticalCenter
                          textFormat: Text.PlainText
                          text: root.provider ? String(root.provider.tokenSource || "").toUpperCase() : ""
                          color: root.faint
                          font.family: root.fontFamily
                          font.pixelSize: Style.font.caption
                          font.bold: true
                          font.letterSpacing: 0.6
                        }
                      }

                      Row {
                        id: geminiBadge
                        anchors.right: parent.right
                        anchors.verticalCenter: parent.verticalCenter
                        spacing: Style.space(5)

                        Rectangle {
                          visible: !!root.provider && root.provider.openSessions > 0
                          anchors.verticalCenter: parent.verticalCenter
                          width: Style.space(6)
                          height: width
                          radius: width / 2
                          color: root.geminiTint
                        }

                        Text {
                          visible: !!root.provider && root.provider.openSessions > 0
                          textFormat: Text.PlainText
                          text: root.provider ? (root.provider.openSessions + (root.provider.openSessions === 1 ? " SESSION" : " SESSIONS")) : ""
                          color: root.geminiTint
                          font.family: root.fontFamily
                          font.pixelSize: Style.font.caption
                          font.bold: true
                          font.letterSpacing: 0.6
                        }
                      }
                    }

                    Column {
                      visible: !!richView.weeklyWin
                      width: parent.width
                      spacing: Style.space(2)

                      FactRow {
                        label: "7d weekly"
                        value: !richView.weeklyWin ? "—"
                          : root.pct(richView.weeklyWin.percent)
                            + (richView.weeklyWin.resetsAt
                              ? " · " + root.formatDuration(root.msUntil(richView.weeklyWin.resetsAt)) + " left"
                                + " (resets " + root.whenLabel(richView.weeklyWin.resetsAt) + ")"
                              : "")
                        valueColor: richView.weeklyWin && richView.weeklyWin.percent >= 0.9 ? root.urgent : root.dim
                      }

                      PaceBar {
                        width: parent.width
                        value: richView.weeklyWin ? richView.weeklyWin.percent : 0
                        mark: richView.weeklyWin ? richView.weeklyWin.elapsedFraction : -1
                        alarming: richView.weeklyWin ? richView.weeklyWin.percent >= 0.9 : false
                      }
                    }

                    Column {
                      visible: !!richView.sessionWin
                      width: parent.width
                      spacing: Style.space(2)

                      FactRow {
                        label: "5h session"
                        value: {
                          var s = richView.sessionWin
                          if (!s) return "—"
                          if (s.idle || !s.resetsAt) return "idle · 5h fresh"
                          return root.pct(s.percent)
                            + " · " + root.formatDuration(root.msUntil(s.resetsAt)) + " left"
                            + " (resets " + root.clockLabel(s.resetsAt) + ")"
                        }
                        valueColor: richView.sessionWin && richView.sessionWin.percent >= 0.9 ? root.urgent : root.dim
                      }

                      PaceBar {
                        width: parent.width
                        value: richView.sessionWin ? richView.sessionWin.percent : 0
                        mark: richView.sessionWin && !richView.sessionWin.idle && richView.sessionWin.resetsAt
                          ? richView.sessionWin.elapsedFraction : -1
                        alarming: richView.sessionWin ? richView.sessionWin.percent >= 0.9 : false
                      }
                    }

                    Row {
                      width: parent.width
                      readonly property real colW: width / 4

                      OverviewStat {
                        width: parent.colW
                        label: richView.isWeekly ? "7D RESET" : "5H RESET"
                        value: richView.primaryWin && richView.primaryWin.resetsAt
                          ? (richView.isWeekly ? root.whenLabel(richView.primaryWin.resetsAt) : root.clockLabel(richView.primaryWin.resetsAt))
                          : "—"
                        sub: richView.primaryWin && richView.primaryWin.resetsAt
                          ? root.formatDuration(root.msUntil(richView.primaryWin.resetsAt)) + " left"
                          : ""
                      }

                      OverviewStat {
                        width: parent.colW
                        label: "ON PACE"
                        value: richView.paceObj ? "~" + root.pct(richView.paceObj.projectedAtReset) : "—"
                        valueColor: richView.paceObj && richView.paceObj.projectedAtReset >= 0.9 ? root.urgent : root.geminiTint
                        sub: richView.paceObj ? "at reset" : ""
                      }

                      OverviewStat {
                        width: parent.colW
                        label: richView.isWeekly && richView.paceObj && richView.paceObj.dailyBudget > 0 ? "BUDGET" : "SESSION"
                        value: richView.isWeekly && richView.paceObj && richView.paceObj.dailyBudget > 0
                          ? "~" + root.pct(richView.paceObj.dailyBudget) + "/d"
                          : (root.provider ? usage.formatTokenCount(root.provider.tokensInSession) : "—")
                        valueColor: richView.isWeekly && richView.paceObj && richView.paceObj.dailyBudget > 0 ? root.geminiTint : root.foreground
                        sub: richView.isWeekly && richView.paceObj && richView.paceObj.dailyBudget > 0 ? "per day" : "5h tokens"
                      }

                      OverviewStat {
                        width: parent.colW
                        label: richView.isWeekly ? "SESSION" : "TODAY"
                        value: richView.isWeekly
                          ? (root.provider ? usage.formatTokenCount(root.provider.tokensInSession) : "—")
                          : (root.provider ? usage.formatTokenCount(root.provider.todayTotalTokens) : "0")
                        sub: richView.isWeekly
                          ? "5h tokens"
                          : (root.provider ? (root.provider.todayPrompts + " prompts") : "")
                      }
                    }
                  }
                }
              }

              // Row 2: Activity summary + 3P Claude/GPT shared allowance
              Rectangle {
                width: richCards.width
                implicitHeight: activityCardCol.implicitHeight + Style.space(22)
                radius: Math.max(Style.cornerRadius, Style.space(7))
                color: root.alpha(root.foreground, 0.03)
                border.width: 1
                border.color: root.alpha(root.foreground, 0.12)

                Column {
                  id: activityCardCol
                  anchors.left: parent.left
                  anchors.right: parent.right
                  anchors.top: parent.top
                  anchors.margins: Style.space(12)
                  spacing: Style.space(10)

                  Item {
                    width: parent.width
                    implicitHeight: Math.max(actTitle.implicitHeight, actBadge.implicitHeight)

                    Text {
                      id: actTitle
                      anchors.left: parent.left
                      anchors.verticalCenter: parent.verticalCenter
                      textFormat: Text.PlainText
                      text: (!!richView.tpSession || !!richView.tpWeekly) ? "Activity & Claude/GPT 3P" : "Activity"
                      color: root.foreground
                      font.family: root.fontFamily
                      font.pixelSize: Style.font.subtitle
                      font.bold: true
                    }

                    Text {
                      id: actBadge
                      anchors.right: parent.right
                      anchors.verticalCenter: parent.verticalCenter
                      textFormat: Text.PlainText
                      text: root.provider && root.provider.email ? root.provider.email : ""
                      color: root.dim
                      font.family: root.fontFamily
                      font.pixelSize: Style.font.caption
                    }
                  }

                  Row {
                    visible: !!richView.tpSession || !!richView.tpWeekly
                    width: parent.width
                    spacing: Style.space(14)
                    readonly property real barW: (width - ((!!richView.tpSession && !!richView.tpWeekly) ? spacing : 0))
                      / ((!!richView.tpSession && !!richView.tpWeekly) ? 2 : 1)

                    Column {
                      visible: !!richView.tpSession
                      width: parent.barW
                      spacing: Style.space(3)

                      FactRow {
                        label: "Claude/GPT 5h"
                        value: {
                          if (!richView.tpSession) return ""
                          if (richView.tpSession.idle || !richView.tpSession.resetsAt) return "fresh"
                          var rem = root.msUntil(richView.tpSession.resetsAt)
                          return root.pct(richView.tpSession.percent) + (rem > 0 ? " · " + root.formatDuration(rem) + " left" : "")
                        }
                        valueColor: richView.tpSession && richView.tpSession.percent >= 0.9 ? root.urgent : root.foreground
                      }

                      PaceBar {
                        width: parent.width
                        value: richView.tpSession ? richView.tpSession.percent : 0
                        mark: richView.tpSession && !richView.tpSession.idle && richView.tpSession.resetsAt
                          ? richView.tpSession.elapsedFraction : -1
                        alarming: richView.tpSession ? richView.tpSession.percent >= 0.9 : false
                      }
                    }

                    Column {
                      visible: !!richView.tpWeekly
                      width: parent.barW
                      spacing: Style.space(3)

                      FactRow {
                        label: "Claude/GPT 7d"
                        value: {
                          if (!richView.tpWeekly) return ""
                          var rem = richView.tpWeekly.resetsAt ? root.msUntil(richView.tpWeekly.resetsAt) : -1
                          return root.pct(richView.tpWeekly.percent) + (rem > 0 ? " · " + root.formatDuration(rem) + " left" : "")
                        }
                        valueColor: richView.tpWeekly && richView.tpWeekly.percent >= 0.9 ? root.urgent : root.foreground
                      }

                      PaceBar {
                        width: parent.width
                        value: richView.tpWeekly ? richView.tpWeekly.percent : 0
                        mark: richView.tpWeekly && richView.tpWeekly.elapsedFraction >= 0
                          ? richView.tpWeekly.elapsedFraction : -1
                        alarming: richView.tpWeekly ? richView.tpWeekly.percent >= 0.9 : false
                      }
                    }
                  }

                  Row {
                    width: parent.width
                    readonly property real colW: width / 4

                    OverviewStat {
                      width: parent.colW
                      label: "TODAY"
                      value: root.provider ? usage.formatTokenCount(root.provider.todayTotalTokens) : "0"
                      sub: root.provider ? (root.provider.todayPrompts + " prompts · " + root.provider.todaySessions + " sess") : ""
                    }

                    OverviewStat {
                      width: parent.colW
                      label: richView.isWeekly ? "THIS WINDOW" : "ALL SESSIONS"
                      value: richView.isWeekly
                        ? (root.provider ? usage.formatTokenCount(root.provider.tokensInWindow) : "—")
                        : (root.provider ? String(root.provider.totalSessions) : "0")
                      sub: richView.isWeekly
                        ? "this week"
                        : (root.provider ? (root.provider.totalPrompts + " prompts") : "")
                    }

                    OverviewStat {
                      width: parent.colW
                      label: "THIS MONTH"
                      value: root.provider ? usage.formatTokenCount(root.provider.tokensInMonth) : "—"
                      sub: root.provider ? (root.provider.activeDays + " active days") : ""
                    }

                    OverviewStat {
                      width: parent.colW
                      label: "3P 7D RESET"
                      value: richView.tpWeekly && richView.tpWeekly.resetsAt ? root.whenLabel(richView.tpWeekly.resetsAt) : "—"
                      sub: richView.tpWeekly && richView.tpWeekly.resetsAt
                        ? root.formatDuration(root.msUntil(richView.tpWeekly.resetsAt)) + " left"
                        : ""
                    }
                  }
                }
              }
            }

            Text {
              width: parent.width
              textFormat: Text.PlainText
              text: "ring: " + (richView.isWeekly ? "week left" : "5h left")
                + (richView.hasBothWindows ? " · bars: 7d & 5h used" : "")
                + " · dot and tick: where linear pace would put you"
                + (richView.tpWeekly ? " · 3P: shared Claude & GPT allowance" : "")
              color: root.faint
              font.family: root.fontFamily
              font.pixelSize: Style.font.caption
              wrapMode: Text.WordWrap
            }

            PanelSeparator {
              visible: !!richView.activePace
              foreground: root.foreground
            }

            Item {
              visible: !!richView.activePace
              width: parent.width
              implicitHeight: Math.max(richPaceHeader.implicitHeight, richPaceSwitch.visible ? richPaceSwitch.implicitHeight : 0)

              PanelSectionHeader {
                id: richPaceHeader
                anchors.left: parent.left
                anchors.verticalCenter: parent.verticalCenter
                text: richView.activePace && richView.activePace.kind === "weekly" ? "PACE THIS WINDOW" : "PACE THIS SESSION"
                foreground: root.foreground
                fontFamily: root.fontFamily
              }

              SegmentSwitch {
                id: richPaceSwitch
                visible: !!richView.paceObj && !!richView.sessionPaceObj
                anchors.right: parent.right
                anchors.verticalCenter: parent.verticalCenter
                labels: root.richPaceChoices.map(function(choice) { return choice.label })
                current: root.richPaceIndex()
                onPicked: function(index) { root.richPaceMode = root.richPaceChoices[index].id }
              }
            }

            Canvas {
              id: richPaceChart
              visible: !!richView.activePace
              width: parent.width
              height: Style.space(220)
              property var providerData: root.provider
              property string paceMode: root.richPaceMode
              onProviderDataChanged: requestPaint()
              onPaceModeChanged: requestPaint()
              onWidthChanged: requestPaint()
              onVisibleChanged: if (visible) requestPaint()
              onPaint: root.paintRichPace(getContext("2d"), width, height, providerData)
            }

            Text {
              visible: !!richView.activePace
              width: parent.width
              textFormat: Text.PlainText
              text: "below the diagonal leaves headroom · above runs dry before the reset · dashed is the projection"
              color: root.faint
              font.family: root.fontFamily
              font.pixelSize: Style.font.caption
              wrapMode: Text.WordWrap
            }

            PanelSeparator { foreground: root.foreground }

            Item {
              width: parent.width
              implicitHeight: Math.max(richTokensHeader.implicitHeight, richLegendRow.implicitHeight)

              PanelSectionHeader {
                id: richTokensHeader
                anchors.left: parent.left
                anchors.verticalCenter: parent.verticalCenter
                text: "TOKENS BY DAY · " + root.monthLongNames[new Date(root.nowMs).getMonth()].toUpperCase()
                foreground: root.foreground
                fontFamily: root.fontFamily
              }

              Row {
                id: richLegendRow
                anchors.right: parent.right
                anchors.verticalCenter: parent.verticalCenter
                spacing: Style.space(5)

                Rectangle {
                  anchors.verticalCenter: parent.verticalCenter
                  width: Style.space(14)
                  height: Math.max(2, Style.space(2))
                  color: root.geminiTint
                }

                Text {
                  textFormat: Text.PlainText
                  text: "Gemini"
                  color: root.dim
                  font.family: root.fontFamily
                  font.pixelSize: Style.font.caption
                }
              }
            }

            Canvas {
              id: richDayChart
              width: parent.width
              height: Style.space(150)
              property var providerData: root.provider
              property string today: root.todayDate()
              property int hoverDay: -1
              property var layout: null
              onProviderDataChanged: requestPaint()
              onTodayChanged: requestPaint()
              onHoverDayChanged: requestPaint()
              onWidthChanged: requestPaint()
              onVisibleChanged: if (visible) requestPaint()
              onPaint: layout = root.paintRichDays(getContext("2d"), width, height, providerData, hoverDay)

              function dayAt(x) {
                if (!layout) return -1
                return root.clamp(Math.floor((x - layout.left) / layout.width * layout.days), 0, layout.last)
              }

              MouseArea {
                id: richDayHover
                anchors.fill: parent
                hoverEnabled: true
                acceptedButtons: Qt.NoButton
                onPositionChanged: function(mouse) { richDayChart.hoverDay = richDayChart.dayAt(mouse.x) }
                onExited: richDayChart.hoverDay = -1
              }

              PanelToolTip {
                visible: richDayHover.containsMouse && richDayChart.hoverDay >= 0
                delay: 0
                x: root.clamp(richDayHover.mouseX - width / 2, 0, Math.max(0, richDayChart.width - width))
                y: -height - Style.space(6)
                text: root.richDayTooltip(richDayChart.hoverDay)
                fontFamily: root.fontFamily
              }
            }

            Text {
              width: parent.width
              textFormat: Text.PlainText
              text: (richView.isWeekly ? "▾ dashed: weekly resets, faint ones still ahead · " : "") + "shaded: weekends · hover a day for its numbers"
              color: root.faint
              font.family: root.fontFamily
              font.pixelSize: Style.font.caption
              wrapMode: Text.WordWrap
            }

            PanelSeparator { foreground: root.foreground }

            Item {
              width: parent.width
              implicitHeight: Math.max(richModelsHeader.implicitHeight, richPeriodSwitch.implicitHeight)

              PanelSectionHeader {
                id: richModelsHeader
                anchors.left: parent.left
                anchors.verticalCenter: parent.verticalCenter
                text: "TOKENS BY MODEL"
                foreground: root.foreground
                fontFamily: root.fontFamily
              }

              SegmentSwitch {
                id: richPeriodSwitch
                anchors.right: parent.right
                anchors.verticalCenter: parent.verticalCenter
                labels: root.richPeriodChoices.map(function(choice) { return choice.label })
                current: root.richPeriodIndex()
                onPicked: function(index) { root.richPeriod = root.richPeriodChoices[index].id }
              }
            }

            RichModelTable {
              width: parent.width
              rows: root.richModelBreakdown()
              totals: root.richModelTotals()
            }

            Text {
              width: parent.width
              horizontalAlignment: Text.AlignRight
              textFormat: Text.PlainText
              text: root.ageText(root.provider ? root.provider.limitsFetchedAt : 0) + " · p period · r refresh"
              color: root.faint
              font.family: root.fontFamily
              font.pixelSize: Style.font.caption
            }
          }

          // ---------- Balance / limits ----------
          PanelSeparator {
            visible: balanceSection.visible || limitsSection.visible
            foreground: root.foreground
          }

          Column {
            id: balanceSection
            visible: !!root.balance && !root.isDashboard
            width: parent.width
            spacing: Style.space(10)

            // The meter shows what is left, not what is used: a prepaid
            // account drains toward empty rather than filling toward a cap.
            readonly property real ratio: root.balance && root.balance.funded > 0
              ? root.clamp(root.balance.remaining / root.balance.funded, 0, 1)
              : -1

            PanelSectionHeader {
              width: parent.width
              text: "BALANCE"
              foreground: root.foreground
              fontFamily: root.fontFamily
            }

            Item {
              width: parent.width
              implicitHeight: Math.max(balanceLabel.implicitHeight, balanceValue.implicitHeight)

              Text {
                id: balanceLabel
                text: "Prepaid credits"
                color: root.foreground
                font.family: root.fontFamily
                font.pixelSize: Style.font.body
                anchors.left: parent.left
                anchors.verticalCenter: parent.verticalCenter
              }

              Text {
                id: balanceValue
                textFormat: Text.PlainText
                text: root.balance ? root.formatMoney(root.balance.remaining, root.balance.currency) : ""
                color: root.balanceAlarming ? root.urgent : root.foreground
                font.family: root.fontFamily
                font.pixelSize: Style.font.caption
                anchors.right: parent.right
                anchors.verticalCenter: parent.verticalCenter
              }
            }

            Meter {
              visible: balanceSection.ratio >= 0
              width: parent.width
              value: balanceSection.ratio
              alarming: root.balanceAlarming
            }

            Text {
              textFormat: Text.PlainText
              visible: text !== ""
              width: parent.width
              text: root.balanceDetailText(root.balance)
              color: root.dim
              font.family: root.fontFamily
              font.pixelSize: Style.font.caption
            }
          }

          Column {
            id: limitsSection
            visible: root.limits.length > 0 && !root.isDashboard
            width: parent.width
            spacing: Style.space(10)

            PanelSectionHeader {
              text: "LIMITS"
              foreground: root.foreground
              fontFamily: root.fontFamily
            }

            Repeater {
              model: root.limits

              LimitRow {
                required property var modelData
                width: limitsSection.width
                window: modelData
              }
            }
          }

          // ---------- Usage ----------
          PanelSeparator {
            visible: usageSection.visible
            foreground: root.foreground
          }

          Column {
            id: usageSection
            visible: !root.isDashboard && !!root.provider && !!root.provider.recentDays && root.provider.recentDays.length > 0
            width: parent.width
            spacing: Style.spacing.md

            readonly property var days: root.provider ? (root.provider.recentDays || []) : []
            readonly property real peak: Math.max(1, root.weekPeak(root.provider))

            PanelSectionHeader {
              width: parent.width
              text: "TOKENS BY DAY"
              foreground: root.foreground
              fontFamily: root.fontFamily
            }

            Repeater {
              model: usageSection.days

              DayRow {
                required property var modelData
                required property int index

                width: usageSection.width
                day: modelData
                ratio: Number(modelData.messageCount || 0) / usageSection.peak
                // By date, not by position: the Claude stats-cache fallback can
                // hand us a window that stops short of today.
                today: String(modelData.date || "") === root.todayDate()
              }
            }
          }

          // ---------- Models ----------
          PanelSeparator {
            visible: modelSection.visible
            foreground: root.foreground
          }

          Column {
            id: modelSection
            visible: root.models.length > 0 && !root.isDashboard
            width: parent.width
            spacing: Style.spacing.md

            PanelSectionHeader {
              width: parent.width
              text: "TOKENS BY MODEL"
              foreground: root.foreground
              fontFamily: root.fontFamily
            }

            Repeater {
              model: root.models

              ModelRow {
                required property var modelData
                width: modelSection.width
                row: modelData
                // Scaled to the heaviest model, so the top row is always full —
                // the same scale-to-peak the weekly chart uses for its busiest day.
                share: modelData.total / Math.max(1, root.models[0].total)
              }
            }
          }

          Text {
            textFormat: Text.PlainText
            visible: text !== ""
            width: parent.width
            topPadding: Style.space(2)
            text: root.footerText()
            color: root.dim
            font.family: root.fontFamily
            font.pixelSize: Style.font.caption
            horizontalAlignment: Text.AlignHCenter
            elide: Text.ElideRight
          }
        }
      }
    }
  }

  // A limit window: label and percentage, meter, and reset countdown.
  component LimitRow: Column {
    id: limitRow
    property var window: null

    readonly property bool alarming: window && window.percent >= 0.9

    spacing: Style.space(6)

    Item {
      width: parent.width
      implicitHeight: Math.max(limitLabel.implicitHeight, limitValue.implicitHeight)

      Text {
        id: limitLabel
        textFormat: Text.PlainText
        // A model-scoped window is titled after its model, and those names run
        // long enough to reach the percentage, so the title gives way first.
        text: limitRow.window ? limitRow.window.title : ""
        color: root.foreground
        font.family: root.fontFamily
        font.pixelSize: Style.font.body
        elide: Text.ElideRight
        anchors.left: parent.left
        anchors.right: limitValue.left
        anchors.rightMargin: Style.spacing.sm
        anchors.verticalCenter: parent.verticalCenter
      }

      Text {
        id: limitValue
        textFormat: Text.PlainText
        text: limitRow.window && limitRow.window.percent >= 0
          ? Math.round(limitRow.window.percent * 100) + "%"
          : "—"
        color: limitRow.alarming ? root.urgent : root.foreground
        font.family: root.fontFamily
        font.pixelSize: Style.font.caption
        anchors.right: parent.right
        anchors.verticalCenter: parent.verticalCenter
      }
    }

    Meter {
      width: parent.width
      value: limitRow.window ? limitRow.window.percent : -1
      alarming: limitRow.alarming
    }

    Text {
      id: resetText
      textFormat: Text.PlainText
      visible: text !== ""
      width: parent.width
      text: {
        var remainingMs = root.resetMsFor(limitRow.window)
        return remainingMs > 0 ? "Resets in " + root.formatDuration(remainingMs) : ""
      }
      color: root.dim
      font.family: root.fontFamily
      font.pixelSize: Style.font.caption
    }
  }

  // Rounded track showing the percentage of the allowance used.
  component Meter: Item {
    id: meter
    property real value: -1
    property bool alarming: false
    property real thickness: Math.max(Style.space(4), Math.round(Style.spacing.controlHeight * 0.14))

    implicitHeight: thickness

    Rectangle {
      id: meterTrack
      anchors.fill: parent
      radius: height / 2
      color: root.track
    }

    Rectangle {
      anchors.left: meterTrack.left
      anchors.verticalCenter: meterTrack.verticalCenter
      height: meterTrack.height
      radius: meterTrack.radius
      width: meterTrack.width * root.clamp(meter.value, 0, 1)
      color: meter.alarming ? root.urgent : root.foreground

      Behavior on width {
        NumberAnimation { duration: 160; easing.type: Easing.OutCubic }
      }
    }

  }

  // One row per day: label, bar, tokens. Today is picked out in full
  // foreground so the week reads as a run-up to right now.
  component DayRow: Item {
    id: dayRow
    property var day: null
    property real ratio: 0
    property bool today: false

    implicitHeight: Math.max(dayLabel.implicitHeight, dayValue.implicitHeight) + Style.spacing.sm

    Text {
      id: dayLabel
      textFormat: Text.PlainText
      text: root.dayLabel(dayRow.day ? dayRow.day.date : "", dayRow.today)
      color: dayRow.today ? root.foreground : root.dim
      font.family: root.fontFamily
      font.pixelSize: Style.font.caption
      font.bold: dayRow.today
      anchors.left: parent.left
      anchors.verticalCenter: parent.verticalCenter
      width: Style.space(52)
    }

    Rectangle {
      id: dayTrack
      anchors.left: dayLabel.right
      anchors.right: dayValue.left
      anchors.leftMargin: Style.space(8)
      anchors.rightMargin: Style.space(10)
      anchors.verticalCenter: parent.verticalCenter
      height: Math.max(Style.space(4), Math.round(Style.spacing.controlHeight * 0.14))
      radius: height / 2
      color: root.track

      Rectangle {
        anchors.left: parent.left
        anchors.verticalCenter: parent.verticalCenter
        height: parent.height
        radius: parent.radius
        width: parent.width * root.clamp(dayRow.ratio, 0, 1)
        color: dayRow.today ? root.foreground : root.alpha(root.foreground, 0.55)

        Behavior on width {
          NumberAnimation { duration: 160; easing.type: Easing.OutCubic }
        }
      }
    }

    Text {
      id: dayValue
      textFormat: Text.PlainText
      text: usage.formatTokenCount(dayRow.day ? Number(dayRow.day.messageCount || 0) : 0)
      color: dayRow.today ? root.foreground : root.dim
      font.family: root.fontFamily
      font.pixelSize: Style.font.caption
      font.bold: true
      horizontalAlignment: Text.AlignRight
      anchors.right: parent.right
      anchors.verticalCenter: parent.verticalCenter
      width: Style.space(52)
    }

    MouseArea {
      id: dayHover
      anchors.fill: parent
      hoverEnabled: true
      acceptedButtons: Qt.NoButton
    }

    PanelToolTip {
      visible: dayHover.containsMouse
      text: root.dayTooltip(dayRow.day, dayRow.today)
      fontFamily: root.fontFamily
    }
  }

  // Model rows read as a table: the share bar fills the row behind the label
  // instead of stacking under it, which keeps the whole dashboard on one screen.
  component ModelRow: Item {
    id: modelRow
    property var row: null
    property real share: 0

    implicitHeight: modelName.implicitHeight + Style.spacing.lg

    Rectangle {
      anchors.fill: parent
      radius: Style.cornerRadius
      color: root.alpha(root.foreground, 0.05)
    }

    Rectangle {
      anchors.left: parent.left
      anchors.top: parent.top
      anchors.bottom: parent.bottom
      width: parent.width * root.clamp(modelRow.share, 0, 1)
      radius: Style.cornerRadius
      color: root.alpha(root.foreground, 0.14)

      Behavior on width {
        NumberAnimation { duration: 160; easing.type: Easing.OutCubic }
      }
    }

    Text {
      id: modelName
      textFormat: Text.PlainText
      text: modelRow.row ? modelRow.row.name : ""
      color: root.foreground
      font.family: root.fontFamily
      font.pixelSize: Style.font.bodySmall
      elide: Text.ElideRight
      anchors.left: parent.left
      anchors.leftMargin: Style.space(8)
      anchors.right: modelTokens.left
      anchors.rightMargin: Style.space(8)
      anchors.verticalCenter: parent.verticalCenter
    }

    Text {
      id: modelTokens
      textFormat: Text.PlainText
      text: modelRow.row ? usage.formatTokenCount(modelRow.row.total) : ""
      color: root.dim
      font.family: root.fontFamily
      font.pixelSize: Style.font.bodySmall
      font.bold: true
      anchors.right: parent.right
      anchors.rightMargin: Style.space(8)
      anchors.verticalCenter: parent.verticalCenter
    }

    MouseArea {
      id: modelHover
      anchors.fill: parent
      hoverEnabled: true
      acceptedButtons: Qt.NoButton
    }

    PanelToolTip {
      visible: modelHover.containsMouse
      text: root.modelTooltip(modelRow.row)
      fontFamily: root.fontFamily
    }
  }

  // Compact segmented switch for the hero's trailing edge: one cell per
  // provider, the current one filled.
  // A row of mutually exclusive choices; the parent owns which one is current.
  component SegmentSwitch: Rectangle {
    id: segments
    property var labels: []
    property int current: 0
    signal picked(int index)

    implicitWidth: segmentRow.implicitWidth + 2
    implicitHeight: segmentRow.implicitHeight + 2
    color: "transparent"
    border.width: 1
    border.color: root.alpha(root.foreground, 0.22)
    radius: Math.max(Style.cornerRadius, Style.space(4))

    Row {
      id: segmentRow
      anchors.centerIn: parent

      Repeater {
        model: segments.labels

        Rectangle {
          id: segmentCell
          required property var modelData
          required property int index
          readonly property bool selected: index === segments.current

          implicitWidth: segmentLabel.implicitWidth + Style.space(18)
          implicitHeight: segmentLabel.implicitHeight + Style.space(9)
          radius: Math.max(Style.cornerRadius - 1, Style.space(3))
          color: selected ? root.alpha(root.foreground, 0.16)
            : (segmentMouse.containsMouse ? root.alpha(root.foreground, 0.06) : "transparent")

          Text {
            id: segmentLabel
            anchors.centerIn: parent
            textFormat: Text.PlainText
            text: String(segmentCell.modelData)
            color: segmentCell.selected ? root.foreground : root.dim
            font.family: root.fontFamily
            font.pixelSize: Style.font.bodySmall
            font.bold: segmentCell.selected
          }

          MouseArea {
            id: segmentMouse
            anchors.fill: parent
            hoverEnabled: true
            cursorShape: Qt.PointingHandCursor
            onClicked: segments.picked(segmentCell.index)
          }
        }
      }
    }
  }

  // Full-width tab bar: distributes tabs evenly on one clean row up to 6
  // entries and wraps gracefully if more providers are ever enabled.
  component ProviderSwitch: Rectangle {
    id: providerSwitch
    visible: root.providers.length > 1
    readonly property int tabCount: root.navTabs.length
    readonly property bool equalRow: tabCount > 0 && tabCount <= 6
    implicitHeight: providerFlow.implicitHeight + Style.space(6)
    color: "transparent"
    border.width: 1
    border.color: root.alpha(root.foreground, 0.22)
    radius: Math.max(Style.cornerRadius, Style.space(4))

    Flow {
      id: providerFlow
      anchors.left: parent.left
      anchors.right: parent.right
      anchors.verticalCenter: parent.verticalCenter
      anchors.leftMargin: Style.space(3)
      anchors.rightMargin: Style.space(3)
      spacing: Style.space(2)

      Repeater {
        model: root.navTabs

        Rectangle {
          id: providerCell
          required property var modelData
          required property int index
          readonly property bool selected: index === root.navIndex

          implicitWidth: providerSwitch.equalRow
            ? Math.max(Style.space(48), Math.floor((providerFlow.width - providerFlow.spacing * (providerSwitch.tabCount - 1)) / providerSwitch.tabCount))
            : Math.min(providerFlow.width, providerLabel.implicitWidth + Style.space(14))
          implicitHeight: providerLabel.implicitHeight + Style.space(8)
          radius: Math.max(Style.cornerRadius - 1, Style.space(3))
          color: selected ? root.alpha(root.foreground, 0.16)
            : (providerMouse.containsMouse ? root.alpha(root.foreground, 0.06) : "transparent")

          Text {
            id: providerLabel
            anchors.centerIn: parent
            width: Math.min(implicitWidth, parent.width - Style.space(8))
            horizontalAlignment: Text.AlignHCenter
            elide: Text.ElideRight
            textFormat: Text.PlainText
            text: String(providerCell.modelData.label || "")
            color: providerCell.selected ? root.foreground : root.dim
            font.family: root.fontFamily
            font.pixelSize: Style.font.bodySmall
            font.bold: providerCell.selected
          }

          MouseArea {
            id: providerMouse
            anchors.fill: parent
            hoverEnabled: true
            cursorShape: Qt.PointingHandCursor
            onClicked: root.selectNav(providerCell.index)
          }
        }
      }
    }
  }

  // One account (1-per-row full-width horizontal card): spacious weekly ring
  // on the left, 5-hour session bar + 4 readable metric columns on the right.
  component AccountTile: Rectangle {
    id: tile
    property var account: null

    readonly property int slot: account ? root.accountIndex(account) : 0
    readonly property color tint: root.accountColor(slot)
    readonly property bool recommended: !!account && !!root.provider && account.id === root.provider.recommended
    readonly property int sessions: account ? Number(account.openSessions || 0) : 0
    readonly property var weekly: account ? account.weekly : null
    readonly property var pace: account ? account.pace : null
    readonly property var grants: account ? account.resetGrants : null
    readonly property bool has5h: root.sessionStarted(account)
    readonly property string notice: root.accountNotice(account)

    radius: Math.max(Style.cornerRadius, Style.space(7))
    color: recommended ? root.alpha(tint, 0.07)
      : (sessions > 0 ? root.alpha(root.secondary, 0.06) : root.alpha(root.foreground, 0.03))
    border.width: 1
    border.color: recommended ? tint
      : (sessions > 0 ? root.alpha(root.secondary, 0.35) : root.alpha(root.foreground, 0.12))
    implicitHeight: tileOuter.implicitHeight + Style.space(22)

    Column {
      id: tileOuter
      anchors.left: parent.left
      anchors.right: parent.right
      anchors.top: parent.top
      anchors.topMargin: Style.space(11)
      anchors.leftMargin: Style.space(12)
      anchors.rightMargin: Style.space(14)
      spacing: Style.space(8)

      Row {
        width: parent.width
        spacing: Style.space(14)

        Item {
          width: Style.space(104)
          height: Style.space(104)
          anchors.verticalCenter: parent.verticalCenter

          Ring {
            id: ring
            anchors.fill: parent
            strokeWidth: Style.space(7)
            free: tile.weekly ? 1 - tile.weekly.percent : -1
            expected: tile.pace ? 1 - tile.pace.elapsedFraction : -1
            tint: tile.tint
          }

          Column {
            anchors.centerIn: ring
            spacing: Style.space(1)

            Text {
              anchors.horizontalCenter: parent.horizontalCenter
              textFormat: Text.PlainText
              text: tile.weekly ? root.pct(1 - tile.weekly.percent) : "—"
              color: tile.weekly && tile.weekly.percent >= 0.9 ? root.urgent : root.foreground
              font.family: root.fontFamily
              font.pixelSize: Style.font.title
              font.bold: true
            }

            Text {
              anchors.horizontalCenter: parent.horizontalCenter
              textFormat: Text.PlainText
              text: tile.weekly ? "week left" : "no limits"
              color: root.dim
              font.family: root.fontFamily
              font.pixelSize: Style.font.caption
            }
          }
        }

        Column {
          width: parent.width - Style.space(118)
          anchors.verticalCenter: parent.verticalCenter
          spacing: Style.space(8)

          Item {
            width: parent.width
            implicitHeight: Math.max(tileNameRow.implicitHeight, tileBadge.implicitHeight)

            Row {
              id: tileNameRow
              anchors.left: parent.left
              anchors.verticalCenter: parent.verticalCenter
              spacing: Style.space(7)

              Rectangle {
                anchors.verticalCenter: parent.verticalCenter
                width: Style.space(7)
                height: width
                radius: width / 2
                color: tile.tint
              }

              Text {
                id: tileName
                textFormat: Text.PlainText
                text: tile.account ? tile.account.name : ""
                color: root.foreground
                font.family: root.fontFamily
                font.pixelSize: Style.font.subtitle
                font.bold: true
              }

              Text {
                visible: !!tile.account && String(tile.account.tierLabel || "") !== ""
                anchors.verticalCenter: parent.verticalCenter
                textFormat: Text.PlainText
                text: tile.account ? String(tile.account.tierLabel || "").toUpperCase() : ""
                color: root.faint
                font.family: root.fontFamily
                font.pixelSize: Style.font.caption
                font.bold: true
                font.letterSpacing: 0.6
              }
            }

            Row {
              id: tileBadge
              anchors.right: parent.right
              anchors.verticalCenter: parent.verticalCenter
              spacing: Style.space(6)

              Rectangle {
                visible: tile.sessions > 0
                anchors.verticalCenter: parent.verticalCenter
                width: Style.space(6)
                height: width
                radius: width / 2
                color: root.secondary
              }

              Text {
                visible: tile.sessions > 0
                textFormat: Text.PlainText
                text: tile.sessions + (tile.sessions === 1 ? " SESSION" : " SESSIONS")
                color: root.secondary
                font.family: root.fontFamily
                font.pixelSize: Style.font.caption
                font.bold: true
                font.letterSpacing: 0.6
              }

              Text {
                visible: tile.recommended
                leftPadding: tile.sessions > 0 ? Style.space(4) : 0
                textFormat: Text.PlainText
                text: "USE"
                color: root.accent
                font.family: root.fontFamily
                font.pixelSize: Style.font.caption
                font.bold: true
                font.letterSpacing: 0.8
              }
            }
          }

          Column {
            visible: !!tile.weekly
            width: parent.width
            spacing: Style.space(2)

            FactRow {
              label: "7d weekly"
              value: tile.weekly
                ? root.pct(tile.weekly.percent) + " · " + root.pct(1 - tile.weekly.percent) + " left"
                : ""
              valueColor: tile.weekly && tile.weekly.percent >= 0.9 ? root.urgent : root.dim
            }

            PaceBar {
              width: parent.width
              value: tile.weekly ? tile.weekly.percent : 0
              mark: tile.pace ? tile.pace.elapsedFraction : -1
              alarming: tile.weekly ? tile.weekly.percent >= 0.9 : false
            }
          }

          Column {
            visible: !!tile.account && !!tile.account.session
            width: parent.width
            spacing: Style.space(2)

            FactRow {
              label: "5h session"
              value: !tile.account || !tile.account.session ? ""
                : (tile.has5h
                  ? root.pct(tile.account.session.percent)
                    + " · " + root.formatDuration(root.msUntil(tile.account.session.resetsAt)) + " left"
                    + " (resets " + root.clockLabel(tile.account.session.resetsAt) + ")"
                  : "idle · 5h fresh")
              valueColor: tile.account && tile.account.session && tile.account.session.percent >= 0.9 ? root.urgent : root.dim
            }

            PaceBar {
              width: parent.width
              value: tile.account && tile.account.session ? tile.account.session.percent : 0
              mark: tile.has5h ? tile.account.session.elapsedFraction : -1
              alarming: tile.account && tile.account.session ? tile.account.session.percent >= 0.9 : false
            }
          }

          Repeater {
            model: root.accountScopedLimits(tile.account)

            Column {
              required property var modelData
              width: parent.width
              spacing: Style.space(2)

              FactRow {
                label: String(modelData.model || modelData.title) + " weekly"
                value: root.pct(modelData.percent) + " · " + root.pct(1 - modelData.percent) + " left"
                valueColor: modelData.percent >= 0.9 ? root.urgent : root.dim
              }

              PaceBar {
                width: parent.width
                value: Number(modelData.percent || 0)
                mark: tile.pace ? tile.pace.elapsedFraction : -1
                alarming: Number(modelData.percent || 0) >= 0.9
              }
            }
          }

          Row {
            width: parent.width
            readonly property real colW: width / 4

            OverviewStat {
              width: parent.colW
              label: "7D RESET"
              value: tile.weekly ? root.whenLabel(tile.weekly.resetsAt) : "—"
              sub: tile.weekly ? root.formatDuration(root.msUntil(tile.weekly.resetsAt)) + " left" : ""
            }

            OverviewStat {
              width: parent.colW
              label: tile.recommended ? "BUDGET" : "ON PACE"
              value: !tile.pace ? "—"
                : (tile.recommended
                  ? "~" + root.pct(tile.pace.dailyBudget) + "/d"
                  : "~" + root.pct(tile.pace.projectedAtReset))
              valueColor: !tile.pace ? root.foreground
                : (!tile.recommended && tile.pace.projectedAtReset >= 0.9 ? root.urgent : tile.tint)
              sub: tile.pace ? (tile.recommended ? "per day" : "at reset") : ""
            }

            OverviewStat {
              width: parent.colW
              label: "THIS WINDOW"
              value: tile.account ? usage.formatTokenCount(Number(tile.account.tokensInWindow || 0)) : "—"
              sub: tile.account && tile.grants ? ("today " + usage.formatTokenCount(Number(tile.account.todayTotalTokens || 0))) : "this week"
            }

            OverviewStat {
              width: parent.colW
              label: tile.grants ? "RESETS LEFT" : "TODAY"
              value: tile.grants
                ? (tile.grants.left === 0 ? "none" : String(tile.grants.left))
                : (tile.account ? usage.formatTokenCount(Number(tile.account.todayTotalTokens || 0)) : "0")
              valueColor: tile.grants && tile.grants.left > 0 ? tile.tint : root.foreground
              sub: tile.grants
                ? (tile.grants.endsAt ? "by " + root.deadlineLabel(tile.grants.endsAt) : "")
                : "tokens"
            }
          }
        }
      }

      Text {
        visible: tile.notice !== ""
        width: parent.width
        textFormat: Text.PlainText
        text: tile.notice
        color: tile.account && tile.account.authStatus !== "ok" ? root.alpha(root.urgent, 0.9) : root.dim
        font.family: root.fontFamily
        font.pixelSize: Style.font.caption
        wrapMode: Text.WordWrap
      }
    }
  }

  component OverviewStat: Column {
    id: statCol
    property string label: ""
    property string value: ""
    property string sub: ""
    property color valueColor: root.foreground
    spacing: Style.space(1)

    Text {
      width: parent.width
      textFormat: Text.PlainText
      text: statCol.label
      color: root.faint
      font.family: root.fontFamily
      font.pixelSize: Style.font.caption
      font.bold: true
      font.letterSpacing: 0.6
      elide: Text.ElideRight
    }

    Text {
      width: parent.width
      textFormat: Text.PlainText
      text: statCol.value
      color: statCol.valueColor
      font.family: root.fontFamily
      font.pixelSize: Style.font.bodySmall
      font.bold: true
      elide: Text.ElideRight
    }

    Text {
      visible: statCol.sub !== ""
      width: parent.width
      textFormat: Text.PlainText
      text: statCol.sub
      color: root.dim
      font.family: root.fontFamily
      font.pixelSize: Style.font.caption
      elide: Text.ElideRight
    }
  }

  // Weekly ring: the arc is what is left, clockwise from the top; the light
  // dot sits just outside the ring where linear pace would leave you.
  component Ring: Canvas {
    id: ring
    property real free: -1
    property real expected: -1
    property color tint: root.foreground
    property real strokeWidth: Style.space(9)

    onFreeChanged: requestPaint()
    onExpectedChanged: requestPaint()
    onTintChanged: requestPaint()
    onStrokeWidthChanged: requestPaint()
    onWidthChanged: requestPaint()
    onVisibleChanged: if (visible) requestPaint()

    onPaint: {
      var ctx = getContext("2d")
      ctx.reset()
      var thickness = ring.strokeWidth
      var cx = width / 2, cy = height / 2
      var r = Math.min(width, height) / 2 - thickness / 2 - Style.space(6)
      var start = -Math.PI / 2
      ctx.lineWidth = thickness
      ctx.lineCap = "round"
      ctx.strokeStyle = root.css(root.track)
      ctx.beginPath()
      ctx.arc(cx, cy, r, 0, Math.PI * 2)
      ctx.stroke()
      if (free > 0.001) {
        ctx.strokeStyle = root.css(tint)
        ctx.beginPath()
        ctx.arc(cx, cy, r, start, start + Math.PI * 2 * Math.min(0.9999, free), false)
        ctx.stroke()
      }
      if (expected >= 0) {
        var angle = start + Math.PI * 2 * root.clamp(expected, 0, 1)
        var outer = r + thickness / 2 + Style.space(3)
        ctx.lineWidth = 1.5
        ctx.fillStyle = root.css(root.paceMark)
        ctx.strokeStyle = root.css(root.surface, 1)
        ctx.beginPath()
        ctx.arc(cx + outer * Math.cos(angle), cy + outer * Math.sin(angle), Style.space(3.5), 0, Math.PI * 2)
        ctx.fill()
        ctx.stroke()
      }
    }
  }

  // Thin used-meter with a tick where linear pace would be.
  component PaceBar: Item {
    id: paceBar
    property real value: 0
    property real mark: -1
    property bool alarming: false
    readonly property real thickness: Math.max(Style.space(5), 4)

    implicitHeight: thickness + Style.space(6)

    Rectangle {
      id: paceTrack
      anchors.left: parent.left
      anchors.right: parent.right
      anchors.verticalCenter: parent.verticalCenter
      height: paceBar.thickness
      radius: height / 2
      color: root.track
    }

    Rectangle {
      anchors.left: paceTrack.left
      anchors.verticalCenter: paceTrack.verticalCenter
      height: paceTrack.height
      radius: paceTrack.radius
      width: paceBar.value > 0 ? Math.max(height, paceTrack.width * root.clamp(paceBar.value, 0, 1)) : 0
      color: paceBar.alarming ? root.urgent : root.foreground
    }

    Rectangle {
      visible: paceBar.mark >= 0
      width: Math.max(2, Style.space(2))
      height: paceBar.height
      radius: width / 2
      x: paceTrack.width * root.clamp(paceBar.mark, 0, 1) - width / 2
      color: root.paceMark
    }
  }

  component FactRow: Item {
    id: fact
    property string label: ""
    property string value: ""
    property color valueColor: root.foreground

    width: parent ? parent.width : 0
    implicitHeight: Math.max(factLabel.implicitHeight, factValue.implicitHeight)

    Text {
      id: factLabel
      anchors.left: parent.left
      textFormat: Text.PlainText
      text: fact.label
      color: root.dim
      font.family: root.fontFamily
      font.pixelSize: Style.font.bodySmall
    }

    Text {
      id: factValue
      anchors.right: parent.right
      textFormat: Text.PlainText
      text: fact.value
      color: fact.valueColor
      font.family: root.fontFamily
      font.pixelSize: Style.font.bodySmall
      font.bold: true
    }
  }

  // Models down, accounts across, the total last. Each account column wears
  // that account's color.
  component ModelTable: Column {
    id: table
    property var rows: []
    readonly property int valueColumns: root.accounts.length + 1
    readonly property real nameWidth: width * 0.28
    readonly property real valueWidth: (width - nameWidth) / valueColumns
    spacing: Style.space(2)

    Row {
      Item { width: table.nameWidth; height: 1 }
      Repeater {
        model: table.valueColumns
        Text {
          required property int index
          readonly property bool isTotal: index === root.accounts.length
          width: table.valueWidth
          horizontalAlignment: Text.AlignRight
          textFormat: Text.PlainText
          text: isTotal ? "Total" : root.accounts[index].name
          color: isTotal ? root.dim : root.accountColor(index)
          font.family: root.fontFamily
          font.pixelSize: Style.font.bodySmall
          font.bold: true
          elide: Text.ElideRight
        }
      }
    }

    Row {
      Item { width: table.nameWidth; height: 1 }
      Repeater {
        model: root.accounts
        Text {
          required property var modelData
          width: table.valueWidth
          horizontalAlignment: Text.AlignRight
          textFormat: Text.PlainText
          text: root.periodCaption(modelData, root.period)
          color: root.faint
          font.family: root.fontFamily
          font.pixelSize: Style.font.caption
          elide: Text.ElideLeft
          bottomPadding: Style.space(4)
        }
      }
    }

    Repeater {
      model: table.rows

      Column {
        id: modelRow
        required property var modelData
        width: table.width
        topPadding: Style.space(3)
        bottomPadding: Style.space(3)

        Row {
          Text {
            width: table.nameWidth
            textFormat: Text.PlainText
            text: modelRow.modelData.name
            color: root.foreground
            font.family: root.fontFamily
            font.pixelSize: Style.font.body
            elide: Text.ElideRight
          }
          Repeater {
            model: table.valueColumns
            Text {
              required property int index
              readonly property bool isTotal: index === root.accounts.length
              readonly property real value: isTotal ? modelRow.modelData.total : modelRow.modelData.perAccount[index]
              width: table.valueWidth
              horizontalAlignment: Text.AlignRight
              textFormat: Text.PlainText
              text: value > 0 ? usage.formatTokenCount(value) : "—"
              color: isTotal ? root.foreground : (value > 0 ? root.dim : root.faint)
              font.family: root.fontFamily
              font.pixelSize: Style.font.body
              font.bold: isTotal
            }
          }
        }
      }
    }

    Row {
      topPadding: Style.space(4)
      Text {
        width: table.nameWidth
        textFormat: Text.PlainText
        text: "All models"
        color: root.dim
        font.family: root.fontFamily
        font.pixelSize: Style.font.body
      }
      Repeater {
        model: table.valueColumns
        Text {
          required property int index
          readonly property bool isTotal: index === root.accounts.length
          width: table.valueWidth
          horizontalAlignment: Text.AlignRight
          textFormat: Text.PlainText
          text: {
            if (!isTotal) return usage.formatTokenCount(root.accountTokenTotal(index))
            var sum = 0
            for (var i = 0; i < root.accounts.length; i++) sum += root.accountTokenTotal(i)
            return usage.formatTokenCount(sum)
          }
          color: isTotal ? root.foreground : root.accountColor(index)
          font.family: root.fontFamily
          font.pixelSize: Style.font.body
          font.bold: true
        }
      }
    }
  }

  // Models down, Input / Output / Cache / Total across (for single-account
  // rich dashboard providers like Antigravity).
  component RichModelTable: Column {
    id: richTable
    property var rows: []
    property var totals: ({ input: 0, output: 0, cache: 0, total: 0 })
    readonly property real nameWidth: width * 0.40
    readonly property real colWidth: (width - nameWidth) / 4
    spacing: Style.space(2)

    Row {
      Item { width: richTable.nameWidth; height: 1 }
      Repeater {
        model: ["In", "Out", "Cache", "Total"]
        Text {
          required property var modelData
          required property int index
          width: richTable.colWidth
          horizontalAlignment: Text.AlignRight
          textFormat: Text.PlainText
          text: String(modelData)
          color: index === 3 ? root.geminiTint : root.dim
          font.family: root.fontFamily
          font.pixelSize: Style.font.bodySmall
          font.bold: true
        }
      }
    }

    Text {
      visible: richTable.rows.length === 0
      width: parent.width
      topPadding: Style.space(8)
      bottomPadding: Style.space(4)
      textFormat: Text.PlainText
      text: "No tokens recorded in this period."
      color: root.faint
      font.family: root.fontFamily
      font.pixelSize: Style.font.bodySmall
    }

    Repeater {
      model: richTable.rows

      Row {
        id: richModelRow
        required property var modelData
        width: richTable.width
        topPadding: Style.space(3)
        bottomPadding: Style.space(3)

        Text {
          width: richTable.nameWidth
          textFormat: Text.PlainText
          text: richModelRow.modelData.name
          color: root.foreground
          font.family: root.fontFamily
          font.pixelSize: Style.font.body
          elide: Text.ElideRight
        }

        Repeater {
          model: [richModelRow.modelData.input, richModelRow.modelData.output, richModelRow.modelData.cache, richModelRow.modelData.total]
          Text {
            required property var modelData
            required property int index
            readonly property real value: Number(modelData || 0)
            width: richTable.colWidth
            horizontalAlignment: Text.AlignRight
            textFormat: Text.PlainText
            text: value > 0 ? usage.formatTokenCount(value) : "—"
            color: index === 3 ? root.foreground : (value > 0 ? root.dim : root.faint)
            font.family: root.fontFamily
            font.pixelSize: Style.font.body
            font.bold: index === 3
          }
        }
      }
    }

    Row {
      visible: richTable.rows.length > 0
      topPadding: Style.space(4)
      Text {
        width: richTable.nameWidth
        textFormat: Text.PlainText
        text: "All models"
        color: root.dim
        font.family: root.fontFamily
        font.pixelSize: Style.font.body
      }
      Repeater {
        model: [richTable.totals.input, richTable.totals.output, richTable.totals.cache, richTable.totals.total]
        Text {
          required property var modelData
          required property int index
          readonly property real value: Number(modelData || 0)
          width: richTable.colWidth
          horizontalAlignment: Text.AlignRight
          textFormat: Text.PlainText
          text: value > 0 ? usage.formatTokenCount(value) : "—"
          color: index === 3 ? root.geminiTint : root.dim
          font.family: root.fontFamily
          font.pixelSize: Style.font.body
          font.bold: true
        }
      }
    }
  }

  component Chip: Rectangle {
    id: chip
    property string label: ""
    property string value: ""
    property bool muted: false

    implicitWidth: chipRow.implicitWidth + Style.space(18)
    implicitHeight: chipRow.implicitHeight + Style.space(10)
    radius: height / 2
    color: root.alpha(root.foreground, 0.07)

    Row {
      id: chipRow
      anchors.centerIn: parent
      spacing: Style.space(5)

      Text {
        visible: chip.label !== ""
        textFormat: Text.PlainText
        text: chip.label
        color: root.dim
        font.family: root.fontFamily
        font.pixelSize: Style.font.bodySmall
      }

      Text {
        textFormat: Text.PlainText
        text: chip.value
        color: chip.muted ? root.dim : root.foreground
        font.family: root.fontFamily
        font.pixelSize: Style.font.bodySmall
      }
    }
  }
}
