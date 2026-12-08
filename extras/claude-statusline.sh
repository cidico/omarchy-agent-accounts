#!/usr/bin/env bash
# Claude Code status line: account | folder+git | model (effort) | context | 5h | 7d | Fable 7d | prompt cache | cost | activity
# Icons come from the terminal's Nerd Font (JetBrainsMono Nerd Font); the session's name (the one other sessions see) follows the account
input=$(cat)
j() { jq -r "$1 // empty" <<<"$input" 2>/dev/null; }
# Account of the running session: a second account runs with CLAUDE_CONFIG_DIR=~/.claude-<name>, the default uses ~/.claude
cfg=${CLAUDE_CONFIG_DIR:-$HOME/.claude}; acct=$(basename "$cfg"); acct=${acct#.}; label=$acct

cwd=$(j '.workspace.current_dir'); [ -z "$cwd" ] && cwd=$(j '.cwd')
model=$(j '.model.display_name')
effort=$(j '.effort.level'); [ -z "$effort" ] && effort=$(j '.effort')
[ -z "$effort" ] && effort=$(jq -r '.effortLevel // empty' "$cfg/settings.json" 2>/dev/null)
fast=$(j '.fast_mode'); agent=$(j '.agent.name'); style=$(j '.output_style.name');
ctx=$(j '.context_window.used_percentage'); ctxsize=$(j '.context_window.context_window_size')
ctxtok=$(j '.context_window.current_usage | (.input_tokens + .cache_creation_input_tokens + .cache_read_input_tokens)')
cost=$(j '.cost.total_cost_usd')
cwarm=$(j '.prompt_cache.warm | tostring'); cexp=$(j '.prompt_cache.expires_at'); creq=$(j '.prompt_cache.requests')
wt=$(j '.worktree.name'); [ -z "$wt" ] && wt=$(j '.workspace.git_worktree')
h5=$(j '.rate_limits.five_hour.used_percentage'); h5r=$(j '.rate_limits.five_hour.resets_at')
d7=$(j '.rate_limits.seven_day.used_percentage'); d7r=$(j '.rate_limits.seven_day.resets_at')

# Fable weekly limit: not in the stdin JSON, so read it from the account usage endpoint (cached 30 min per account)
# One fetch at a time per account (the lock is shared with the Agent Accounts bar widget), and a failed fetch
# backs off instead of retrying on every 10s refresh: 60s, doubling on each 429 up to 10 min.
usage_cache=~/.cache/claude-statusline-usage-$acct.json
usage_lock=~/.cache/claude-statusline-usage-$acct.lock
usage_attempt=~/.cache/claude-statusline-usage-$acct.attempt
usage_due() {
  local now at bo; now=$(date +%s)
  [ -f "$usage_cache" ] && [ $(( now - $(stat -c %Y "$usage_cache") )) -le 1800 ] && return 1
  if [ -f "$usage_attempt" ]; then read -r at bo < "$usage_attempt"; [ $(( now - ${at:-0} )) -lt "${bo:-60}" ] && return 1; fi
  return 0
}
fetch_usage() {
  local tok code at bo tmp="$usage_cache.tmp.$$"; tok=$(jq -r '.claudeAiOauth.accessToken // empty' "$cfg/.credentials.json" 2>/dev/null)
  [ -z "$tok" ] && return
  mkdir -p ~/.cache
  # cedar_ember=1 adds the limit resets left; the endpoint fills it only for Claude Code's own User-Agent
  local ver ua=claude-code; ver=$(j .version); [ -n "$ver" ] && ua="claude-cli/$ver (external, cli)"
  code=$(curl -s -m 3 -o "$tmp" -w '%{http_code}' 'https://api.anthropic.com/api/oauth/usage?cedar_ember=1' -H "Authorization: Bearer $tok" \
    -H "anthropic-beta: oauth-2025-04-20" -H "User-Agent: $ua")
  if [ "$code" = 200 ] && jq -e '.limits' "$tmp" >/dev/null 2>&1; then
    mv "$tmp" "$usage_cache" && log_usage
    rm -f "$usage_attempt"
  else
    bo=60
    if [ "$code" = 429 ] && [ -f "$usage_attempt" ]; then
      read -r at bo < "$usage_attempt"; bo=$(( ${bo:-30} * 2 )); [ "$bo" -lt 60 ] && bo=60; [ "$bo" -gt 600 ] && bo=600
    fi
    printf '%s %s\n' "$(date +%s)" "$bo" > "$usage_attempt"
  fi
  rm -f "$tmp"
}
# Usage history per account: one row whenever a percentage changes (compared against transcripts later)
usage_log=~/.local/state/claude-usage-$acct.tsv
log_usage() {
  local row; row=$(jq -r '[
      (.limits[] | select(.kind=="session") | .percent) // "",
      (.limits[] | select(.kind=="weekly_all") | .percent) // "",
      ([.limits[] | select(.kind=="weekly_scoped" and .scope.model.display_name=="Fable")][0].percent) // "",
      (.limits[] | select(.kind=="weekly_all") | .resets_at[0:16]) // ""] | @tsv' "$usage_cache" 2>/dev/null) || return
  [ -f "$usage_log" ] || printf 'time\tsession_pct\tweekly_pct\tfable_weekly_pct\tweekly_resets_at\n' > "$usage_log"
  [ "$(tail -n1 "$usage_log" | cut -f2-)" = "$row" ] || printf '%s\t%s\n' "$(date -Is)" "$row" >> "$usage_log"
}
if usage_due; then
  ( flock -n 9 || exit 0; usage_due && fetch_usage ) 9>"$usage_lock"
fi
fb=$(jq -r '[.limits[]? | select(.kind=="weekly_scoped" and .scope.model.display_name=="Fable")][0] | "\(.percent // "") \(.resets_at // "")"' "$usage_cache" 2>/dev/null)
fbp=${fb%% *}; fbr=""
[ -n "${fb#* }" ] && [ "${fb#* }" != "$fb" ] && fbr=$(date -d "${fb#* }" +%s 2>/dev/null)

# Fixed 256-color codes: the Omarchy theme remaps the 16 ANSI colors (its "green" is amber, its "yellow" dark red)
c256() { printf '\e[38;5;%sm' "$1"; }
R=$'\e[0m'; DIM=$'\e[2m'; B=$'\e[1m'; I=$'\e[3m'
GRN=$(c256 114); AMB=$(c256 214); RED=$(c256 203); TRK=$(c256 238); GRY=$(c256 244)
BLU=$(c256 111); LAV=$(c256 183); CYN=$(c256 117); ORG=$(c256 215); MNY=$(c256 150)
SEP=" $(c256 240)│$R "
CLK='󰥔 '
now=$(date +%s)

color() { local p=${1%.*}; if [ "$p" -ge 85 ]; then printf %s "$RED"; elif [ "$p" -ge 60 ]; then printf %s "$AMB"; else printf %s "$GRN"; fi; }
bar() { local p=${1%.*} w=6 f i s=""; f=$(( (p*w+50)/100 )); [ $f -gt $w ] && f=$w; [ $p -gt 0 ] && [ $f -eq 0 ] && f=1
  s+=$(color "$1"); for ((i=0;i<f;i++)); do s+="━"; done; s+=$TRK; for ((;i<w;i++)); do s+="━"; done; printf %s "$s$R"; }
until_reset() { local t=$(( $1 - now )); [ $t -le 0 ] && { printf agora; return; }
  local d=$((t/86400)) h=$(( (t%86400)/3600 )) m=$(( (t%3600)/60 ))
  if [ $d -gt 0 ]; then printf '%dd%dh' $d $h; elif [ $h -gt 0 ]; then printf '%dh%02dm' $h $m; else printf '%dm' $m; fi; }
ktok() { local n=$1
  if [ "$n" -ge 1000000 ]; then awk -v n="$n" 'BEGIN { v = n / 1e6; printf (v == int(v) ? "%dM" : "%.1fM"), v }'
  elif [ "$n" -ge 1000 ]; then printf '%dk' $(( (n + 500) / 1000 )); else printf '%d' "$n"; fi; }
# label label_color pct resets_at [compact]: compact drops the bar and shows the reset only once the limit gets close
meter() { [ -z "$3" ] && return
  local p=${3%.*}
  if [ -n "$5" ]; then printf '%s%s%s %s%d%%%s' "$2" "$1" "$R" "$(color "$3")" "$p" "$R"
  else printf '%s%s%s %s %s%d%%%s' "$2" "$1" "$R" "$(bar "$3")" "$(color "$3")" "$p" "$R"; fi
  [ -n "$4" ] && { [ -z "$5" ] || [ "$p" -ge 50 ]; } && printf ' %s%s%s%s' "$GRY" "$CLK" "$(until_reset "$4")" "$R"; }
join() { local out="" s; for s in "$@"; do [ -n "$s" ] && out+="${out:+$SEP}$s"; done; printf '%s\n' "$out"; }

# account: a colored tag, teal for the default ~/.claude and gold for any other
[ "$acct" = claude ] && AC=$'\e[1;38;5;232;48;5;109m' || AC=$'\e[1;38;5;232;48;5;179m'
acct_seg="$AC $label $R"
# Session name, the one other sessions use to message this one: Claude Code keeps it per process in
# $cfg/sessions/<pid>.json next to the session id; /rename changes it there too
sid=$(j '.session_id')
if [ -n "$sid" ]; then
  sfile=$(grep -l -F "\"$sid\"" "$cfg"/sessions/*.json 2>/dev/null | head -n1)
  sname=$([ -n "$sfile" ] && jq -r '.name // empty' "$sfile" 2>/dev/null)
  [ -n "$sname" ] && acct_seg+=" "$'\e[1;38;5;255;48;5;61m'" $sname $R"
fi

# folder + git: repository blue, worktree amber, branch lavender, pending changes orange
g() { git -C "$cwd" --no-optional-locks "$@" 2>/dev/null; }
root=$(g rev-parse --show-toplevel)
if [ -n "$root" ]; then
  rel="${cwd#$root}"; rel="${rel#/}"; proj=$(basename "$root")
  # Inside a linked worktree, name the main repository and then the worktree
  dirs=$(g rev-parse --path-format=absolute --git-dir --git-common-dir); common=${dirs##*$'\n'}
  if [ "${dirs%%$'\n'*}" != "$common" ]; then proj=$(basename "$(dirname "$common")"); [ -z "$wt" ] && wt=$(basename "$root"); fi
  git_seg="$B$BLU$proj$R"; [ -n "$wt" ] && git_seg+=" $AMB󰙅 $wt$R"; [ -n "$rel" ] && git_seg+="$BLU$DIM/$rel$R"
  b=$(g symbolic-ref --short HEAD || g rev-parse --short HEAD); git_seg+=" $LAV $I$b$R"
  c=$(g rev-list --left-right --count '@{upstream}...HEAD')
  if [ -n "$c" ]; then bh=${c%%[[:space:]]*}; ah=${c##*[[:space:]]}
    [ "$ah" -gt 0 ] && git_seg+=" $CYN↑$ah$R"; [ "$bh" -gt 0 ] && git_seg+=" $CYN↓$bh$R"; fi
  n=$(g status --porcelain | wc -l); [ "$n" -gt 0 ] && git_seg+=" $ORG±$n$R"
else
  git_seg="$BLU${cwd/#$HOME/~}$R"
fi

# model (effort): each model family and each effort level has its own color
case $model in *Fable*) mc=213 ;; *Opus*) mc=216 ;; *Sonnet*) mc=117 ;; *Haiku*) mc=151 ;; *) mc=252 ;; esac
case $effort in low) ec=245 ;; medium) ec=151 ;; high) ec=222 ;; xhigh) ec=215 ;; max) ec=203 ;; *) ec=245 ;; esac
model_seg="$B$(c256 $mc)${model:-?}$R"
[ -n "$effort" ] && model_seg+=" $I$(c256 $ec)($effort)$R"
[ "$fast" = true ] && model_seg+=" $AMB⚡fast$R"
[ -n "$agent" ] && model_seg+=" $CYN@$agent$R"
[ -n "$style" ] && [ "$style" != default ] && model_seg+=" $LAV✦$style$R"

# context and limits: green, amber from 60%, red from 85%
ctx_seg=""
if [ -n "$ctx" ]; then
  ci=${ctx%.*}
  [ -z "$ctxtok" ] && [ -n "$ctxsize" ] && ctxtok=$(( ci * ctxsize / 100 ))
  tok=""; [ -n "$ctxtok" ] && [ -n "$ctxsize" ] && tok=" $GRY$(ktok "$ctxtok")/$(ktok "$ctxsize")$R"
  if [ "$ci" -ge 80 ]; then ctx_seg="$B$RED⚠ ctx $ci% — /compact$R$tok"
  else ctx_seg="${CYN}ctx$R $(bar "$ctx") $(color "$ctx")$ci%$R$tok"; fi
fi

# Fable gets the full meter only while it is the session model
case $model in *Fable*) fable_seg=$(meter "Fable 7d" "$(c256 213)" "$fbp" "$fbr") ;; *) fable_seg=$(meter "Fable" "$(c256 213)" "$fbp" "$fbr" compact) ;; esac

# Prompt cache: time left before the next message has to rebuild it
cache_seg=""
if [ "${creq:-0}" -gt 0 ]; then
  left=$(( ${cexp:-0} - now ))
  if [ "$cwarm" = true ] && [ "$left" -gt 0 ]; then
    [ "$left" -gt 300 ] && cc=$GRN || cc=$AMB
    cache_seg="${CYN}cache$R $cc$(until_reset "$cexp")$R"
  elif [ "$cwarm" = false ] || [ "$left" -le 0 ]; then
    cache_seg="${CYN}cache$R ${RED}frio$R"
  fi
fi

cost_seg=""; [ -n "$cost" ] && cost_seg=$(printf '%s$%.2f%s' "$MNY" "$cost" "$R")

# Activity: what the session is doing now, written by claude-activity.sh from the hooks, and for how long
act_seg=""; adir=${XDG_RUNTIME_DIR:-/tmp}/claude-activity
if [ -n "$sid" ] && [ -f "$adir/$sid.state" ]; then
  IFS=$'\x1f' read -r at kind text < "$adir/$sid.state"
  # An interrupted turn fires no hook: the transcript's last message is then the interruption itself
  tp=$(j '.transcript_path')
  if { [ "$kind" = think ] || [ "$kind" = tool ]; } && [ -f "$tp" ] && [ "$(tail -n 8 "$tp" | jq -rR 'fromjson?
      | select(.type == "user" or .type == "assistant")
      | if .type == "user" and (.message.content | if type == "array" then .[0].text? // "" else tostring end
          | startswith("[Request interrupted by user")) then "int" else "no" end' 2>/dev/null | tail -n1)" = int ]; then
    kind=idle; text="interrompido — sua vez"; at=$(stat -c %Y "$tp")
  fi
  case $kind in
    think) ic=$'\U000F09D1'; kc=$LAV ;; tool) ic=$'\U000F0493'; kc=$BLU ;; wait) ic=$'\U000F009E'; kc=$B$RED ;;
    bg) ic=$'\U000F051F'; kc=$AMB ;; err) ic=$'\U000F0026'; kc=$B$RED ;; *) ic=$'\U000F05E0'; kc=$GRN ;;
  esac
  t=$(( now - ${at:-$now} )); [ $t -lt 0 ] && t=0
  if [ $t -lt 60 ]; then el="${t}s"; elif [ $t -lt 3600 ]; then el=$(printf '%dm%02ds' $((t/60)) $((t%60))); else el=$(printf '%dh%02dm' $((t/3600)) $((t%3600/60))); fi
  act_seg="$kc$ic $text$R $GRY$el$R"
  # Subagents still running, and any of them stuck on a permission prompt nobody sees
  nag=0; await=""
  for f in "$adir/$sid.agents"/*; do [ -f "$f" ] || continue; nag=$((nag+1)); IFS=$'\x1f' read -r ast atx < "$f"; [ "$ast" = wait ] && await=$atx; done
  [ $nag -gt 0 ] && [ "$kind" != bg ] && act_seg+=" $CYN"$'\U000F06A9'" $nag$R"
  [ -n "$await" ] && act_seg+=" $B$RED"$'\U000F009E'" agente pede permissão: $await$R"
fi

join "$acct_seg" "$git_seg" "$model_seg" "$ctx_seg" "$(meter 5h "$CYN" "$h5" "$h5r")" "$(meter 7d "$CYN" "$d7" "$d7r")" "$fable_seg" "$cache_seg" "$cost_seg" "$act_seg"
