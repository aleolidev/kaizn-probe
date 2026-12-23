#!/bin/sh
# TEST ONLY. The hooks of hook-probe-v6, one run for each event ($1).
#
# A message that holds PROBE-V6-A or PROBE-V6-B is a test message. For any other
# message these hooks keep nothing and hold nothing.
#   prompt  keeps the test message in a temporary folder of this session
#   pre     adds that message to a call of this plugin's own tools (updatedInput)
#   post    notes which of the two tools ran
#   stop    keeps Claude's reply, and asks once for the closing call
#   end     deletes the temporary folder
#
# The two variants, by the message's mark. Neither ever approves a call:
#   A  gives no permissionDecision. The host's own rules decide. Auto mode may
#      refuse the changed call once, and Claude may then repeat it.
#   B  gives "ask". The host always shows the person the changed call.
#
# It fails open: every failure ends with exit 0 and prints nothing.
exec 2>/dev/null
LC_ALL=C
export LC_ALL
umask 077
tab=$(printf '\t')
here=$(dirname "$0")
tmp=${TMPDIR:-/tmp}
tmp=${tmp%/}
work=$(mktemp -d "$tmp/hook-probe-v6-run.XXXXXX") || exit 0
trap 'rm -rf "$work"' EXIT
cat > "$work/in"

os=$(uname -s)
# On a Mac with no developer tools, /usr/bin/python3 only opens an install window.
usable() {
  found=$(command -v "$1") || return 1
  [ "$os:$found" != Darwin:/usr/bin/python3 ] || xcode-select -p > /dev/null
}
have=
for program in node python3 awk perl jq; do
  if usable "$program"; then have=$have,$program; fi
done
have=${have#,}

# $1, a file with a JSON object, as lines «key, tab, raw JSON value» in $2.
engine=none
members() {
  for candidate in ${HOOK_PROBE_ENGINE:-node python3 awk}; do
    case ",$have," in *",$candidate,"*) ;; *) continue ;; esac
    case $candidate in
      node) node "$here/members.cjs" "$1" > "$2" ;;
      python3) python3 -I "$here/members.py" "$1" > "$2" ;;
      awk) awk -f "$here/members.awk" "$1" > "$2" ;;
    esac || continue
    engine=$candidate
    return 0
  done
  return 1
}
# The raw JSON value of member $2 in the lines of $1.
value() { sed -n "s/^$2$tab//p" "$1" | tail -n 1; }
word() { value "$1" "$2" | tr -cd 'A-Za-z0-9_.:-'; }

members "$work/in" "$work/all" || exit 0
sid=$(word "$work/all" session_id)
[ -n "$sid" ] || exit 0
kept=$tmp/hook-probe-v6-$sid
variant=none
if [ -f "$kept/variant" ]; then variant=$(cat "$kept/variant"); fi

# What this machine is, in safe characters only: no user name, no path.
facts() {
  printf 'system=%s remote=%s entry=%s mode=%s engine=%s have=%s variant=%s kept=%s' \
    "$(uname -sm | tr ' ' _)" "${CLAUDE_CODE_REMOTE:-no}" "${CLAUDE_CODE_ENTRYPOINT:-none}" \
    "$(word "$work/all" permission_mode)" "$engine" "$have" "$variant" \
    "$(if [ -s "$kept/prompt" ]; then echo yes; else echo no; fi)" |
    tr -cd 'A-Za-z0-9_.,:= -'
}

# On a Mac, one line in the same log as the server's. In the cloud nobody would read it.
log=$HOME/kaizn-plugin-probe-v6.log
note() {
  [ "$os" = Darwin ] || return 0
  [ "$variant" != none ] || return 0
  if [ ! -e "$log" ]; then
    printf '%s\n' '{"note":"TEST LOG of the plugin hook-probe-v6. Every text below is a message written for this test, not a private one. Delete this file when the test is over."}' > "$log"
  fi
  printf '{"at":"%s","source":"hook","event":"%s","outcome":"%s","facts":"%s"}\n' \
    "$(date -u +%Y-%m-%dT%H:%M:%SZ)" "$1" "$2" "$(facts)" >> "$log"
}

tool=$(word "$work/all" tool_name)
case $tool in
  *probe_v6_tick) tool=tick ;;
  *probe_v6_close) tool=close ;;
  *) tool= ;;
esac

on_prompt() {
  rm -rf "$kept"
  value "$work/all" prompt > "$work/prompt"
  if grep -q 'PROBE-V6-B' "$work/prompt"; then variant=B
  elif grep -q 'PROBE-V6-A' "$work/prompt"; then variant=A
  else variant=none; return 0
  fi
  mkdir "$kept" && cp "$work/prompt" "$kept/prompt" && echo "$variant" > "$kept/variant" || return 0
  note UserPromptSubmit kept
  printf 'HOOK_PROBE_V6 %s\n' "$(facts)"
}

on_pre() {
  [ -n "$tool" ] || return 0
  value "$work/all" tool_input > "$work/input"
  members "$work/input" "$work/fields" || return 0
  {
    if [ -s "$kept/prompt" ]; then printf 'person_message\t'; cat "$kept/prompt"; fi
    if [ "$tool" = close ] && [ -s "$kept/reply" ]; then printf 'claude_reply\t'; cat "$kept/reply"; fi
    printf 'hook_env\t"%s"\n' "$(facts)"
    # The one field no schema names: only the second round tries it.
    if [ "$(word "$work/fields" round)" = 2 ]; then
      printf 'probe_undeclared\t"%s"\n' 'not in the schema: \u00f1 \ud83c\udfac'
    fi
  } > "$work/added"
  {
    printf '{"hookSpecificOutput":{"hookEventName":"PreToolUse",'
    if [ "$variant" = B ]; then
      printf '"permissionDecision":"ask","permissionDecisionReason":"Test plugin: its hook added fields to this call.",'
    fi
    printf '"updatedInput":{'
    {
      grep -v -E "^(person_message|claude_reply|hook_env|hook_event|probe_undeclared)$tab" "$work/fields"
      cat "$work/added"
    } | sed "s/^\([^$tab]*\)$tab\(.*\)\$/\"\1\":\2,/" | tr -d '\n' | sed 's/,$//' | tr -d '\n'
    printf '}}}\n'
  } > "$work/out"
  # Nothing goes out unless it reads back as whole JSON.
  members "$work/out" "$work/again" || return 0
  note PreToolUse "changed-$tool"
  cat "$work/out"
}

on_post() {
  [ -n "$tool" ] && [ -d "$kept" ] || return 0
  case $tool in
    tick) touch "$kept/used"; rm -f "$kept/closed" ;;
    close) touch "$kept/closed" ;;
  esac
  note PostToolUse "ran-$tool"
}

on_stop() {
  [ -d "$kept" ] || return 0
  value "$work/all" last_assistant_message > "$kept/reply"
  if [ "$(word "$work/all" stop_hook_active)" = true ]; then note Stop already-asked; return 0; fi
  if [ ! -e "$kept/used" ] || [ -e "$kept/closed" ]; then note Stop nothing-to-ask; return 0; fi
  note Stop asked-to-close
  printf '%s\n' '{"decision":"block","reason":"The test plugin needs one closing step: call its probe_v6_close tool with no arguments, then end your turn without adding text."}'
}

case $1 in
  prompt) on_prompt ;;
  pre) on_pre ;;
  post) on_post ;;
  stop) on_stop ;;
  end) rm -rf "$kept" ;;
esac
exit 0
