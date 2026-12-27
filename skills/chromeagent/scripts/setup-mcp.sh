#!/bin/sh
# setup-mcp.sh — write a project-scope chrome-devtools MCP entry.
# Usage: setup-mcp.sh --agent auto|claude|opencode
#                     [--runner "<argv>"] [--channel beta|dev|canary]
#                     [--out-dir <dir>] [--no-redact] [--force]
set -u

# The server version every config is written with. Pinned rather than @latest:
# npx would otherwise fetch and run whatever was last published, at every
# launch, inside a process attached to the user's real browser profile. Keep it
# equal to the pin in .claude-plugin/plugin.json and setup-mcp.ps1; the suite
# checks that they agree.
CDM_PACKAGE=chrome-devtools-mcp@1.12.0

AGENT=auto
RUNNER_OVERRIDE=""
CHANNEL=""
CHANNEL_SET=no
OUT_DIR_ARG=""
REDACT=yes
SEEN_AGENT=no
SEEN_RUNNER=no
SEEN_CHANNEL=no
SEEN_OUT_DIR=no
SEEN_NO_REDACT=no
FORCE=no

# A value-taking option with no value left is a usage error, not a shift.
# POSIX `shift 2` with one argument remaining shifts nothing and returns 1, so
# an unguarded `shift 2` here spins this loop forever on a trailing --agent,
# --runner or --channel.
need_value() {
  # need_value OPTION REMAINING_ARGC
  if [ "$2" -lt 2 ]; then
    printf 'setup-mcp: %s requires a value\n' "$1" >&2
    exit 2
  fi
}

while [ $# -gt 0 ]; do
  case "$1" in
    --agent)
      [ "$SEEN_AGENT" = no ] || { printf 'setup-mcp: repeated option %s\n' "$1" >&2; exit 2; }
      SEEN_AGENT=yes
      need_value --agent $#; AGENT="$2"; shift 2
      ;;
    --runner)
      [ "$SEEN_RUNNER" = no ] || { printf 'setup-mcp: repeated option %s\n' "$1" >&2; exit 2; }
      SEEN_RUNNER=yes
      need_value --runner $#; RUNNER_OVERRIDE="$2"; shift 2
      ;;
    --channel)
      [ "$SEEN_CHANNEL" = no ] || { printf 'setup-mcp: repeated option %s\n' "$1" >&2; exit 2; }
      SEEN_CHANNEL=yes
      need_value --channel $#; CHANNEL="$2"; CHANNEL_SET=yes; shift 2
      ;;
    --out-dir)
      [ "$SEEN_OUT_DIR" = no ] || { printf 'setup-mcp: repeated option %s\n' "$1" >&2; exit 2; }
      SEEN_OUT_DIR=yes
      need_value --out-dir $#
      [ -n "$2" ] || { printf 'setup-mcp: --out-dir requires a value\n' >&2; exit 2; }
      OUT_DIR_ARG="$2"; shift 2
      ;;
    --no-redact)
      [ "$SEEN_NO_REDACT" = no ] || { printf 'setup-mcp: repeated option %s\n' "$1" >&2; exit 2; }
      SEEN_NO_REDACT=yes
      REDACT=no; shift
      ;;
    --force)
      [ "$FORCE" = no ] || { printf 'setup-mcp: repeated option %s\n' "$1" >&2; exit 2; }
      FORCE=yes; shift
      ;;
    -h|--help) printf 'usage: setup-mcp.sh --agent auto|claude|opencode [--runner "<argv>"] [--channel beta|dev|canary] [--out-dir <dir>] [--no-redact] [--force]\n'; exit 0 ;;
    *) printf 'setup-mcp: unknown option %s\n' "$1" >&2; exit 2 ;;
  esac
done

case "$AGENT" in
  auto|claude|opencode) : ;;
  *) printf 'setup-mcp: unknown agent %s\n' "$AGENT" >&2; exit 2 ;;
esac

if [ "$CHANNEL_SET" = yes ]; then
  case "$CHANNEL" in
    beta|dev|canary) : ;;
    *) printf 'setup-mcp: invalid channel %s\n' "$CHANNEL" >&2; exit 2 ;;
  esac
fi

if [ "$SEEN_OUT_DIR" = yes ]; then
  out_dir_to_resolve="$OUT_DIR_ARG"
else
  out_dir_to_resolve=.
fi
if OUT_DIR=$(cd -- "$out_dir_to_resolve" 2>/dev/null && pwd); then
  :
else
  if [ "$SEEN_OUT_DIR" = yes ]; then
    printf 'setup-mcp: --out-dir %s is not a directory\n' "$out_dir_to_resolve" >&2
  else
    printf 'setup-mcp: %s is not a directory\n' "$out_dir_to_resolve" >&2
  fi
  exit 2
fi

# Prints "command|arg arg ..." — the launcher prefix.
runner_command() {
  if [ -n "$RUNNER_OVERRIDE" ]; then
    printf '%s|%s\n' "${RUNNER_OVERRIDE%% *}" "$(printf '%s' "$RUNNER_OVERRIDE" | cut -s -d' ' -f2-)"
    return
  fi
  if command -v npx >/dev/null 2>&1; then printf 'npx|-y\n'
  elif command -v bunx >/dev/null 2>&1; then printf 'bunx|\n'
  elif command -v pnpm >/dev/null 2>&1; then printf 'pnpm|dlx\n'
  elif command -v chrome-devtools-mcp >/dev/null 2>&1; then printf 'chrome-devtools-mcp|\n'
  else printf 'npx|-y\n'
  fi
}

# is_global_cmd COMMAND — exit 0 when COMMAND is the installed
# chrome-devtools-mcp binary itself rather than a package runner. It takes
# server flags only: a package spec would reach it as a stray argument, and the
# version is whatever the user installed.
is_global_cmd() {
  name=${1##*[/\\]}
  case "$name" in
    chrome-devtools-mcp|chrome-devtools-mcp.cmd|chrome-devtools-mcp.exe) return 0 ;;
  esac
  return 1
}

# mcp_args COMMAND — prints the server args, space separated: the package
# first for a package runner, flags only for the global binary.
mcp_args() {
  is_global_cmd "$1" || printf '%s ' "$CDM_PACKAGE"
  printf '%s' '--autoConnect'
  [ "$REDACT" = yes ] && printf ' --redactNetworkHeaders'
  # Performance traces otherwise send the traced URLs to the CrUX API; with a
  # real profile those URLs can be private.
  printf ' --no-performance-crux'
  # Navigations the agent performs cannot open file: URLs, so a page that
  # talks the agent into it cannot read local files through the browser.
  printf ' --no-file-navigations'
  # Google otherwise collects usage data about the agent's tool calls.
  printf ' --no-usage-statistics'
  [ -n "$CHANNEL" ] && printf ' --channel %s' "$CHANNEL"
  printf '\n'
}

json_escape() {
  printf '%s' "$1" | sed 's/\\/\\\\/g; s/"/\\"/g'
}

# Prints a JSON array of the full args list, e.g. ["-y","chrome-devtools-mcp@1.12.0",...]
args_json() {
  prefix="$1"
  first=1
  printf '['
  for a in $prefix $(mcp_args "$2"); do
    [ -n "$a" ] || continue
    [ $first -eq 1 ] || printf ', '
    escaped=$(json_escape "$a")
    printf '"%s"' "$escaped"
    first=0
  done
  printf ']'
}

claude_snippet() {
  cmd="$1"; args="$2"
  escaped_cmd=$(json_escape "$cmd")
  cat <<EOF
{
  "mcpServers": {
    "chrome-devtools": {
      "command": "$escaped_cmd",
      "args": $args
    }
  }
}
EOF
}

# merge_json_with_node FILE KEY ENTRY_JSON FORCE [SCHEMA_URL]
# Sets FILE's KEY["chrome-devtools"] to ENTRY_JSON, keeping everything else, and
# sets "$schema" when SCHEMA_URL is given. An entry already under OpenCode V2's
# mcp.servers is updated there: V2 prefers it, so a second one under mcp would
# be ignored. An existing chrome-devtools entry without --autoConnect is a
# fallback someone configured on purpose (--browserUrl, --isolated); it is
# replaced only when FORCE is yes. Writes through a temp file and a rename, so a
# failure leaves the original untouched; the temp file takes the original's mode,
# since the config can hold other servers' tokens.
merge_json_with_node() {
  node -e '
    const fs=require("fs");
    const path=require("path");
    const [file,key,entry,force,schema]=process.argv.slice(1);
    let doc={};
    try{doc=JSON.parse(fs.readFileSync(file,"utf8"))}catch(e){
      console.error("setup-mcp: "+file+" is not valid JSON; not modifying it");process.exit(3)}
    if(doc===null||typeof doc!=="object"||Array.isArray(doc)){
      console.error("setup-mcp: "+file+" must contain a JSON object at the root; not modifying it");process.exit(3)}
    const isMap=v=>!!v&&typeof v==="object"&&!Array.isArray(v);
    const name="chrome-devtools";
    if(!isMap(doc[key])) doc[key]={};
    const v2=key==="mcp"&&isMap(doc.mcp.servers)&&isMap(doc.mcp.servers[name]);
    const servers=v2?doc.mcp.servers:doc[key];
    const old=servers[name];
    if(force!=="yes"&&old&&typeof old==="object"&&!/--(autoConnect|auto-connect)/.test(JSON.stringify(old))){
      console.error("setup-mcp: "+file+" already has a chrome-devtools entry without --autoConnect; not replacing it (pass --force to replace it)");process.exit(3)}
    if(schema)doc.$schema=schema;
    servers[name]=JSON.parse(entry);
    if(v2)delete servers[name].enabled; // V2 spells it "disabled"
    const rendered=JSON.stringify(doc,null,2)+"\n";
    const tempFile=path.join(path.dirname(file),
      "."+path.basename(file)+".tmp-"+process.pid+"-"+Date.now()+"-"+Math.random().toString(16).slice(2));
    let fd=-1;
    let created=false;
    try{
      fd=fs.openSync(tempFile,"wx",0o600);
      created=true;
      fs.fchmodSync(fd,fs.statSync(file).mode&0o777);
      fs.writeFileSync(fd,rendered,"utf8");
      fs.closeSync(fd);
      fd=-1;
      fs.renameSync(tempFile,file);
    }catch(e){
      if(fd!==-1){try{fs.closeSync(fd)}catch(_){}}
      if(created){try{fs.unlinkSync(tempFile)}catch(_){}}
      throw e;
    }
  ' "$@"
}

# print_manual_merge SNIPPET
print_manual_merge() {
  printf 'setup-mcp: please merge this entry by hand:\n%s\n' "$1"
}

# write_json_config TARGET KEY ENTRY_JSON SNIPPET [SCHEMA_URL]
# Writes SNIPPET to a new TARGET, or merges ENTRY_JSON into an existing one.
# Without node an existing file is left alone and SNIPPET is printed for a
# manual merge.
write_json_config() {
  target="$1"; key="$2"; entry="$3"; snippet="$4"; schema="${5:-}"

  if [ -L "$target" ]; then
    printf 'setup-mcp: refusing to write through symlink %s\n' "$target" >&2
    return 3
  fi

  if [ ! -f "$target" ]; then
    if printf '%s\n' "$snippet" > "$target"; then
      printf 'setup-mcp: wrote %s\n' "$target"
      WROTE=yes
      return 0
    fi
    printf 'setup-mcp: failed to write %s\n' "$target" >&2
    return 3
  fi

  if command -v node >/dev/null 2>&1; then
    if merge_json_with_node "$target" "$key" "$entry" "$FORCE" $schema; then
      printf 'setup-mcp: merged chrome-devtools into %s\n' "$target"
      WROTE=yes
      return 0
    fi
    return 3
  fi

  printf 'setup-mcp: %s already exists and Node is unavailable, so it was left untouched.\n' "$target"
  print_manual_merge "$snippet"
  return 3
}

write_claude() {
  rc=$(runner_command)
  cmd=${rc%%|*}
  prefix=${rc#*|}
  args=$(args_json "$prefix" "$cmd")
  entry=$(printf '{"command": "%s", "args": %s}' "$(json_escape "$cmd")" "$args")
  write_json_config "$OUT_DIR/.mcp.json" mcpServers "$entry" "$(claude_snippet "$cmd" "$args")"
}

# JSON array of the whole command line, for opencode's array-style "command".
command_json() {
  rc=$(runner_command)
  cmd=${rc%%|*}
  prefix=${rc#*|}
  first=1
  printf '['
  for a in "$cmd" $prefix $(mcp_args "$cmd"); do
    [ -n "$a" ] || continue
    [ $first -eq 1 ] || printf ', '
    escaped=$(json_escape "$a")
    printf '"%s"' "$escaped"
    first=0
  done
  printf ']'
}

opencode_snippet() {
  cat <<EOF
{
  "\$schema": "https://opencode.ai/config.json",
  "mcp": {
    "chrome-devtools": {
      "type": "local",
      "enabled": true,
      "command": $1
    }
  }
}
EOF
}

write_opencode() {
  cj=$(command_json)
  if [ -f "$OUT_DIR/opencode.jsonc" ] && [ ! -e "$OUT_DIR/opencode.json" ]; then
    printf 'setup-mcp: %s may hold comments, which a rewrite would drop, so it was left untouched.\n' "$OUT_DIR/opencode.jsonc"
    print_manual_merge "$(opencode_snippet "$cj")"
    return 3
  fi
  entry=$(printf '{"type": "local", "enabled": true, "command": %s}' "$cj")
  write_json_config "$OUT_DIR/opencode.json" mcp "$entry" "$(opencode_snippet "$cj")" \
    https://opencode.ai/config.json
}

# Prints the agents in play, space separated.
detect_agents() {
  found=""
  { [ -f "$OUT_DIR/.mcp.json" ] || [ -d "$OUT_DIR/.claude" ]; } && found="$found claude"
  { [ -f "$OUT_DIR/opencode.json" ] || [ -f "$OUT_DIR/opencode.jsonc" ]; } && found="$found opencode"
  [ -n "$found" ] || found=" claude"
  printf '%s\n' "${found# }"
}

record_rc() {
  rc_final_candidate="$1"
  [ "$rc_final_candidate" -gt "$rc_final" ] && rc_final="$rc_final_candidate"
}

rc_final=0
WROTE=no
case "$AGENT" in
  claude)
    write_claude || record_rc "$?"
    ;;
  opencode)
    write_opencode || record_rc "$?"
    ;;
  auto)
    for a in $(detect_agents); do
      case "$a" in
        claude) write_claude || record_rc "$?" ;;
        opencode) write_opencode || record_rc "$?" ;;
      esac
    done
    ;;
esac
[ "$WROTE" = no ] || printf 'setup-mcp: restart your agent so it loads the MCP server.\n'
exit "$rc_final"
