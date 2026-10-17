#!/usr/bin/env bash
# Hook for every Claude Code event that changes what the session is doing; the status line shows it last.
# State lives in tmpfs, per session: <sid>.state holds "epoch US kind US text", <sid>.agents/ one file per
# running subagent ("state US type"). Kinds: think, tool, wait (needs the person), bg, idle, err.
input=$(cat)
dir=${XDG_RUNTIME_DIR:-/tmp}/claude-activity
US=$'\x1f'

IFS=$US read -r sid ev agent atype tool detail trigger source bgsum agents_bg crons err < <(jq -r '
  def short: tostring | gsub("\\s+"; " ") | ltrimstr(" ") | if length > 48 then .[0:47] + "…" else . end;
  def base: tostring | split("/") | last;
  (.tool_input // {}) as $i
  | (.tool_name // "") as $t
  | (if $t == "Bash" then ($i.description // $i.command)
     elif ($t | test("^(Edit|Write|Read|NotebookEdit)$")) then (($i.file_path // $i.notebook_path // "") | base)
     elif $t == "Grep" or $t == "Glob" then $i.pattern
     elif $t == "Agent" or $t == "Task" then ($i.description // $i.subagent_type)
     elif $t == "Skill" then $i.skill
     elif $t == "WebSearch" then $i.query
     elif $t == "WebFetch" then (($i.url // "") | sub("^https?://"; "") | split("/")[0])
     elif $t == "Workflow" then ($i.name // "")
     else "" end) as $d
  | (.background_tasks // []) as $bg
  | ($bg | map(select(.type == "local_agent")) | length) as $na
  | ($bg | length - $na) as $no
  | [ .session_id // "", .hook_event_name // "", .agent_id // "", .agent_type // "", $t, ($d // "" | short),
      .trigger // "", .source // "",
      ([ (if $na == 1 then "1 agente" elif $na > 1 then "\($na) agentes" else empty end),
         (if $no == 1 then "1 tarefa" elif $no > 1 then "\($no) tarefas" else empty end) ] | join(" + ")),
      $na, (.session_crons // [] | length), (.error // "" | short) ]
  | map(tostring) | join("\u001f")' <<<"$input" 2>/dev/null)
[ -z "$sid" ] && exit 0
mkdir -p "$dir/$sid.agents"
state=$dir/$sid.state
set_state() { printf '%s%s%s%s%s\n' "$(date +%s)" "$US" "$1" "$US" "$2" > "$state.tmp" && mv "$state.tmp" "$state"; }

# A subagent's own events only matter when it stops for a permission nobody sees
if [ -n "$agent" ] && [ "$ev" != SubagentStart ] && [ "$ev" != SubagentStop ]; then
  f=$dir/$sid.agents/$agent
  case $ev in
    PermissionRequest) printf 'wait%s%s\n' "$US" "${detail:-$tool} (${atype:-agente})" > "$f" ;;
    PostToolUse|PostToolUseFailure) [ -f "$f" ] && [ "$(cut -d"$US" -f1 "$f")" = wait ] && printf 'run%s%s\n' "$US" "${atype:-agente}" > "$f" ;;
  esac
  exit 0
fi

case $ev in
  SessionStart)
    [ "$source" = compact ] && exit 0
    rm -f "$dir/$sid.agents"/*; set_state idle "pronto — sua vez" ;;
  SessionEnd) rm -rf "$state" "$dir/$sid.agents" ;;
  UserPromptSubmit|PostToolUse|PostToolUseFailure) set_state think "pensando" ;;
  PreToolUse)
    case $tool in
      Bash) set_state tool "rodando: $detail" ;;
      Agent|Task) set_state tool "lançando agente: $detail" ;;
      Edit|Write|NotebookEdit) set_state tool "editando $detail" ;;
      Read) set_state tool "lendo $detail" ;;
      Grep|Glob) set_state tool "buscando $detail" ;;
      WebSearch) set_state tool "pesquisando: $detail" ;;
      WebFetch) set_state tool "abrindo $detail" ;;
      Skill) set_state tool "skill $detail" ;;
      Workflow) set_state tool "workflow ${detail:-rodando}" ;;
      AskUserQuestion) set_state wait "esperando sua resposta" ;;
      ExitPlanMode) set_state wait "esperando você aprovar o plano" ;;
      mcp__*) t=${tool#mcp__}; set_state tool "mcp ${t%%__*}: ${t#*__}" ;;
      *) set_state tool "$tool" ;;
    esac ;;
  PermissionRequest) set_state wait "esperando sua permissão: ${detail:-$tool}" ;;
  PreCompact) set_state think "compactando o contexto" ;;
  PostCompact) [ "$trigger" = manual ] && set_state idle "pronto — sua vez" || set_state think "pensando" ;;
  SubagentStart) printf 'run%s%s\n' "$US" "${atype:-agente}" > "$dir/$sid.agents/$agent" ;;
  SubagentStop) rm -f "$dir/$sid.agents/$agent" ;;
  Stop)
    # The turn's own list of background work is authoritative: no agent in it means none is running
    [ "${agents_bg:-0}" = 0 ] && rm -f "$dir/$sid.agents"/*
    if [ -n "$bgsum" ]; then set_state bg "esperando $bgsum em segundo plano"
    elif [ "${crons:-0}" != 0 ]; then set_state bg "esperando o loop agendado"
    else set_state idle "pronto — sua vez"; fi ;;
  StopFailure) set_state err "parou com erro: ${err:-API}" ;;
esac
exit 0
