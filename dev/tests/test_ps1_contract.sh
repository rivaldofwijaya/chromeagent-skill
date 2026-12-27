# shellcheck shell=sh
if ! host_tool_path pwsh >/dev/null 2>&1; then
  printf 'skip test_ps1_contract.sh — pwsh not installed\n'
else

run_ps1() {
  (cd "$SANDBOX/project" && HOME="$HOME" pwsh -NoProfile -File "$REPO_ROOT/skills/chromeagent/scripts/preflight.ps1" 2>/dev/null)
}

test_case "ps1: emits the same key set in the same order as the sh probe"
link_host_tool pwsh
out=$(run_ps1)
keys=$(printf '%s\n' "$out" | sed -n 's/^\([A-Z_]*\)=.*/\1/p' | tr '\n' ' ')
expected="PLATFORM RUNNER RUNNER_CMD CHROME_PATH CHROME_CHANNEL CHROME_VERSION CHROME_MAJOR CHROME_OK USER_DATA_DIR CHROME_RUNNING DEBUG_PORT DEBUG_REACHABLE MCP_CONFIG_FILE MCP_CONFIGURED STATUS "
if [ "$keys" = "$expected" ]; then _ok "key order matches"; else _fail "key order was: $keys"; fi

test_case "ps1: stable wins across roots over beta in a preferred root"
link_host_tool pwsh
stub_cmd npx 'exit 0'
export ProgramFiles=pf
export LOCALAPPDATA=lad
mkdir -p "$CHROMEAGENT_ROOT/pf/Google/Chrome Beta/Application" \
  "$CHROMEAGENT_ROOT/lad/Google/Chrome/Application"
printf '%s\n' beta > "$CHROMEAGENT_ROOT/pf/Google/Chrome Beta/Application/chrome.exe"
printf '%s\n' stable > "$CHROMEAGENT_ROOT/lad/Google/Chrome/Application/chrome.exe"
out=$(run_ps1)
unset ProgramFiles LOCALAPPDATA
assert_kv CHROME_CHANNEL stable "$out"

test_case "ps1: a missing runner does not blank the chrome fields"
link_host_tool pwsh
export CHROMEAGENT_FAKE_CHROME="stable|C:/fake/chrome.exe|145.0.7300.20|C:/fake/UserData"
out=$(run_ps1)
unset CHROMEAGENT_FAKE_CHROME
assert_kv RUNNER none "$out"
assert_kv CHROME_PATH "C:/fake/chrome.exe" "$out"
assert_kv CHROME_CHANNEL stable "$out"
assert_kv CHROME_VERSION "145.0.7300.20" "$out"
assert_kv CHROME_MAJOR 145 "$out"
assert_kv CHROME_OK yes "$out"
assert_kv USER_DATA_DIR "C:/fake/UserData" "$out"
assert_kv DEBUG_PORT 9222 "$out"
assert_status NODE_MISSING "$out"

test_case "ps1: a fake chrome 143 yields CHROME_TOO_OLD"
link_host_tool pwsh
stub_cmd npx 'exit 0'
export CHROMEAGENT_FAKE_CHROME="stable|C:/fake/chrome.exe|143.0.7000.1|C:/fake/UserData"
out=$(run_ps1)
unset CHROMEAGENT_FAKE_CHROME
assert_kv CHROME_MAJOR 143 "$out"
assert_status CHROME_TOO_OLD "$out"

test_case "ps1: a fake chrome 145 with no config yields NOT_CONFIGURED"
link_host_tool pwsh
stub_cmd npx 'exit 0'
export CHROMEAGENT_FAKE_CHROME="stable|C:/fake/chrome.exe|145.0.7300.20|C:/fake/UserData"
out=$(run_ps1)
unset CHROMEAGENT_FAKE_CHROME
assert_kv CHROME_OK yes "$out"
assert_status NOT_CONFIGURED "$out"

test_case "ps1: wrongly-cased autoConnect is not detected"
link_host_tool pwsh
stub_cmd npx 'exit 0'
export CHROMEAGENT_FAKE_CHROME="stable|C:/fake/chrome.exe|145.0.7300.20|C:/fake/UserData"
printf '%s\n' '{"mcpServers":{"chrome-devtools":{"command":"npx","args":["--autoconnect"]}}}' > "$SANDBOX/project/.mcp.json"
out=$(run_ps1)
unset CHROMEAGENT_FAKE_CHROME
assert_kv MCP_CONFIGURED no "$out"
assert_status NOT_CONFIGURED "$out"

test_case "ps1: a user-scope server in ~/.claude.json is detected"
link_host_tool pwsh
stub_cmd npx 'exit 0'
export CHROMEAGENT_FAKE_CHROME="stable|C:/fake/chrome.exe|145.0.7300.20|C:/fake/UserData"
printf '%s\n' '{"mcpServers":{"chrome-devtools":{"command":"npx","args":["-y","chrome-devtools-mcp@latest","--autoConnect"]}},"projects":{}}' > "$HOME/.claude.json"
out=$(run_ps1)
unset CHROMEAGENT_FAKE_CHROME
assert_kv MCP_CONFIGURED yes "$out"
assert_contains 'MCP_CONFIG_FILE=.*\.claude\.json' "$out"

test_case "ps1: a local-scope server for this project in ~/.claude.json is detected"
link_host_tool pwsh
stub_cmd npx 'exit 0'
export CHROMEAGENT_FAKE_CHROME="stable|C:/fake/chrome.exe|145.0.7300.20|C:/fake/UserData"
project_dir=$(cd "$SANDBOX/project" && { pwd -W 2>/dev/null || pwd; })  # pwd -W: the D:/... form Claude Code writes on Windows
printf '{"mcpServers":{},"projects":{"%s":{"mcpServers":{"chrome-devtools":{"command":"npx","args":["--autoConnect"]}}}}}\n' "$project_dir" > "$HOME/.claude.json"
out=$(run_ps1)
unset CHROMEAGENT_FAKE_CHROME
assert_kv MCP_CONFIGURED yes "$out"

test_case "ps1: another project's local-scope server in ~/.claude.json does not count"
link_host_tool pwsh
stub_cmd npx 'exit 0'
export CHROMEAGENT_FAKE_CHROME="stable|C:/fake/chrome.exe|145.0.7300.20|C:/fake/UserData"
printf '%s\n' '{"mcpServers":{},"projects":{"/some/other/project":{"mcpServers":{"chrome-devtools":{"command":"npx","args":["--autoConnect"]}}}}}' > "$HOME/.claude.json"
out=$(run_ps1)
unset CHROMEAGENT_FAKE_CHROME
assert_kv MCP_CONFIGURED no "$out"
assert_status NOT_CONFIGURED "$out"

# These two set CLAUDE_CONFIG_DIR rather than HOME: on Windows, PowerShell's
# $HOME comes from USERPROFILE, so a sandbox HOME would not reach it.
test_case "ps1: under Claude Code an installed plugin's manifest provides the server"
link_host_tool pwsh
stub_cmd npx 'exit 0'
export CHROMEAGENT_FAKE_CHROME="stable|C:/fake/chrome.exe|145.0.7300.20|C:/fake/UserData"
ip_root="$SANDBOX/cfg/plugins/cache/chromeagent-skill/chromeagent/1.0.0"
mkdir -p "$ip_root/.claude-plugin" "$ip_root/skills/chromeagent"
cp "$REPO_ROOT/.claude-plugin/plugin.json" "$ip_root/.claude-plugin/"
cp -R "$REPO_ROOT/skills/chromeagent/scripts" "$ip_root/skills/chromeagent/"
out=$(cd "$SANDBOX/project" && CLAUDECODE=1 CLAUDE_CONFIG_DIR="$SANDBOX/cfg" pwsh -NoProfile -File "$ip_root/skills/chromeagent/scripts/preflight.ps1" 2>/dev/null)
unset CHROMEAGENT_FAKE_CHROME
assert_kv MCP_CONFIGURED yes "$out"
assert_contains 'MCP_CONFIG_FILE=.*plugin\.json' "$out"

test_case "ps1: a clone's plugin manifest does not count under Claude Code"
link_host_tool pwsh
stub_cmd npx 'exit 0'
export CHROMEAGENT_FAKE_CHROME="stable|C:/fake/chrome.exe|145.0.7300.20|C:/fake/UserData"
mkdir -p "$SANDBOX/cfg/plugins"
out=$(cd "$SANDBOX/project" && CLAUDECODE=1 CLAUDE_CONFIG_DIR="$SANDBOX/cfg" pwsh -NoProfile -File "$REPO_ROOT/skills/chromeagent/scripts/preflight.ps1" 2>/dev/null)
unset CHROMEAGENT_FAKE_CHROME
assert_kv MCP_CONFIGURED no "$out"
assert_status NOT_CONFIGURED "$out"

test_case "ps1: the kebab-case --auto-connect counts"
link_host_tool pwsh
stub_cmd npx 'exit 0'
export CHROMEAGENT_FAKE_CHROME="stable|C:/fake/chrome.exe|145.0.7300.20|C:/fake/UserData"
printf '%s\n' '{"mcpServers":{"chrome-devtools":{"command":"npx","args":["--auto-connect"]}}}' > "$SANDBOX/project/.mcp.json"
assert_kv MCP_CONFIGURED yes "$(run_ps1)"
unset CHROMEAGENT_FAKE_CHROME

test_case "ps1: under Claude Code another agent's config does not count"
link_host_tool pwsh
stub_cmd npx 'exit 0'
export CHROMEAGENT_FAKE_CHROME="stable|C:/fake/chrome.exe|145.0.7300.20|C:/fake/UserData"
printf '%s\n' '{"mcp":{"chrome-devtools":{"command":["npx","--autoConnect"]}}}' > "$SANDBOX/project/opencode.jsonc"
assert_kv MCP_CONFIGURED yes "$(run_ps1)"
assert_kv MCP_CONFIGURED no "$(CLAUDECODE=1 run_ps1)"
unset CHROMEAGENT_FAKE_CHROME

test_case "ps1: the configured channel is the one probed, and an absent one does not count"
link_host_tool pwsh
stub_cmd npx 'exit 0'
# Not ProgramFiles: Windows resets it when a 64-bit process starts.
export LOCALAPPDATA=lad
mkdir -p "$CHROMEAGENT_ROOT/lad/Google/Chrome Beta/Application" "$CHROMEAGENT_ROOT/lad/Google/Chrome/Application"
printf '%s\n' beta > "$CHROMEAGENT_ROOT/lad/Google/Chrome Beta/Application/chrome.exe"
printf '%s\n' stable > "$CHROMEAGENT_ROOT/lad/Google/Chrome/Application/chrome.exe"
printf '%s\n' '{"mcpServers":{"chrome-devtools":{"command":"npx","args":["--autoConnect","--channel","beta"]}}}' > "$SANDBOX/project/.mcp.json"
out=$(run_ps1)
assert_kv CHROME_CHANNEL beta "$out"
assert_kv MCP_CONFIGURED yes "$out"
rm "$CHROMEAGENT_ROOT/lad/Google/Chrome Beta/Application/chrome.exe"
out=$(run_ps1)
unset LOCALAPPDATA
assert_kv CHROME_CHANNEL stable "$out"
assert_kv MCP_CONFIGURED no "$out"

run_setup_ps1() {
  (cd "$SANDBOX/project" && HOME="$HOME" pwsh -NoProfile -File "$REPO_ROOT/skills/chromeagent/scripts/setup-mcp.ps1" "$@" 2>&1)
}

run_setup_ps1_timeout() {
  # run_setup_ps1_timeout SECONDS ARGS... -> prints command output and
  # "rc=<code>" or "rc=TIMEOUT". The output file keeps the bounded command
  # single-shot, so a failed timeout assertion cannot be followed by a hang.
  secs="$1"; shift
  timeout_output="$SANDBOX/ps1-timeout.out"
  ( cd "$SANDBOX/project" && HOME="$HOME" pwsh -NoProfile -File "$REPO_ROOT/skills/chromeagent/scripts/setup-mcp.ps1" "$@" >"$timeout_output" 2>&1 ) &
  rp=$!
  ( sleep "$secs"; kill -9 "$rp" 2>/dev/null ) &
  wp=$!
  wait "$rp" 2>/dev/null; rc=$?
  kill "$wp" 2>/dev/null
  if [ "$rc" -eq 137 ]; then printf 'rc=TIMEOUT\n'; else printf 'rc=%s\n' "$rc"; fi
  cat "$timeout_output"
  rm -f "$timeout_output"
}

run_setup_ps1_with_move_failure() {
  agent="$1"
  (cd "$SANDBOX/project" && HOME="$HOME" SETUP_AGENT="$agent" SETUP_PS1_PATH="$REPO_ROOT/skills/chromeagent/scripts/setup-mcp.ps1" pwsh -NoProfile -Command '
    function Move-Item {
      param([string]$LiteralPath, [string]$Destination, [switch]$Force)
      throw "injected move failure"
    }
    & $env:SETUP_PS1_PATH -Agent $env:SETUP_AGENT
    exit $LASTEXITCODE
  ' 2>&1)
}

test_case "ps1 setup: writes .mcp.json for claude"
link_host_tool pwsh
stub_cmd npx 'exit 0'
out=$(run_setup_ps1 -Agent claude)
rc=$?
if [ "$rc" -eq 0 ]; then _ok "exit 0"; else _fail "expected exit 0, got $rc"; fi
body=$(cat "$SANDBOX/project/.mcp.json" 2>/dev/null || true)
assert_contains 'chrome-devtools' "$body"
assert_contains 'autoConnect' "$body"
assert_contains 'redactNetworkHeaders' "$body"
assert_contains 'no-performance-crux' "$body"
assert_contains 'no-file-navigations' "$body"
assert_contains 'no-usage-statistics' "$body"

test_case "ps1 setup: -OutDir writes into the named directory, not cwd"
link_host_tool pwsh
stub_cmd npx 'exit 0'
out_dir="$SANDBOX/target"
mkdir "$out_dir"
out=$(run_setup_ps1 -Agent claude -OutDir "$out_dir")
rc=$?
if [ "$rc" -eq 0 ]; then _ok "exit 0"; else _fail "expected exit 0, got $rc"; fi
if [ -f "$out_dir/.mcp.json" ]; then _ok "named directory received .mcp.json"; else _fail "named directory did not receive .mcp.json"; fi
if [ ! -e "$SANDBOX/project/.mcp.json" ]; then _ok "cwd did not receive .mcp.json"; else _fail "cwd received .mcp.json"; fi

test_case "ps1 setup: attached -OutDir value writes into the named directory"
link_host_tool pwsh
stub_cmd npx 'exit 0'
out_dir="$SANDBOX/target"
mkdir "$out_dir"
out=$(run_setup_ps1 -Agent opencode "-OutDir:$out_dir")
rc=$?
if [ "$rc" -eq 0 ]; then _ok "exit 0"; else _fail "expected exit 0, got $rc"; fi
if [ -f "$out_dir/opencode.json" ]; then _ok "attached value directory received opencode.json"; else _fail "attached value directory did not receive opencode.json"; fi
if [ ! -e "$SANDBOX/project/opencode.json" ]; then _ok "cwd did not receive opencode.json"; else _fail "cwd received opencode.json"; fi

test_case "ps1 setup: -OutDir rejects a nonexistent directory"
link_host_tool pwsh
stub_cmd npx 'exit 0'
out_dir="$SANDBOX/missing"
out=$(run_setup_ps1 -Agent claude -OutDir "$out_dir")
rc=$?
if [ "$rc" -eq 2 ]; then _ok "exit 2"; else _fail "expected exit 2, got $rc"; fi
assert_contains_text "setup-mcp: -OutDir $(ps_arg "$out_dir") is not a directory" "$out"
if [ ! -e "$out_dir" ]; then _ok "nonexistent directory was not created"; else _fail "nonexistent directory was created"; fi
if [ ! -e "$SANDBOX/project/.mcp.json" ]; then _ok "cwd was not written"; else _fail "cwd was written"; fi

test_case "ps1 setup: -OutDir rejects a file"
link_host_tool pwsh
stub_cmd npx 'exit 0'
out_dir="$SANDBOX/not-a-directory"
printf '%s\n' original > "$out_dir"
out=$(run_setup_ps1 -Agent claude -OutDir "$out_dir")
rc=$?
if [ "$rc" -eq 2 ]; then _ok "exit 2"; else _fail "expected exit 2, got $rc"; fi
assert_contains_text "setup-mcp: -OutDir $(ps_arg "$out_dir") is not a directory" "$out"
if [ -f "$out_dir" ] && [ "$(cat "$out_dir")" = original ]; then
  _ok "file target was left untouched"
else
  _fail "file target was changed"
fi


test_case "ps1 setup: refuses dangling symlink targets without creating pointed-at files"
link_host_tool pwsh
stub_cmd npx "exit 0"
mkdir -p "$HOME/elsewhere"
for agent in claude opencode; do
  if [ "$agent" = claude ]; then target_name=.mcp.json; else target_name=opencode.json; fi
  target="$SANDBOX/project/$target_name"
  pointed_to="$HOME/elsewhere/config.json"
  if ! make_symlink "$pointed_to" "$target"; then
    _skip "this platform will not create a symlink (Windows: needs admin or Developer Mode)"
    break
  fi
  out=$(run_setup_ps1 -Agent "$agent")
  rc=$?
  if [ "$rc" -eq 3 ]; then _ok "exit 3"; else _fail "expected exit 3, got $rc"; fi
  assert_contains_text "setup-mcp: refusing to write through symlink $(ps_path "$target")" "$out"
  if [ -L "$target" ]; then _ok "$target remained a symlink"; else _fail "$target was replaced"; fi
  if [ ! -e "$pointed_to" ]; then _ok "pointed-at file was not created"; else _fail "pointed-at file was created"; fi
done

test_case "ps1 setup: directory-shaped targets fail without writing inside them"
link_host_tool pwsh
stub_cmd npx 'exit 0'
for agent in claude opencode; do
  if [ "$agent" = claude ]; then target_name=.mcp.json; else target_name=opencode.json; fi
  target="$SANDBOX/project/$target_name"
  mkdir "$target"
  out=$(run_setup_ps1 -Agent "$agent")
  rc=$?
  if [ "$rc" -eq 3 ]; then _ok "exit 3"; else _fail "expected exit 3, got $rc"; fi
  assert_contains_text "setup-mcp: failed to write $(ps_path "$target")" "$out"
  if [ -d "$target" ] && [ -z "$(ls -A "$target")" ]; then
    _ok "$target remained an empty directory"
  else
    _fail "$target was changed or received a temp file"
  fi
done

test_case "ps1 setup: default output directory remains cwd"
link_host_tool pwsh
stub_cmd npx 'exit 0'
run_setup_ps1 -Agent claude >/dev/null
rc=$?
if [ "$rc" -eq 0 ]; then _ok "exit 0"; else _fail "expected exit 0, got $rc"; fi
if [ -f "$SANDBOX/project/.mcp.json" ]; then _ok "cwd received .mcp.json"; else _fail "cwd did not receive .mcp.json"; fi

test_case "ps1 setup: success message names the absolute target"
link_host_tool pwsh
stub_cmd npx 'exit 0'
out=$(run_setup_ps1 -Agent claude)
rc=$?
if [ "$rc" -eq 0 ]; then _ok "exit 0"; else _fail "expected exit 0, got $rc"; fi
assert_contains_text "setup-mcp: wrote $(ps_path "$SANDBOX/project/.mcp.json")" "$out"
assert_not_contains 'wrote ./' "$out"

test_case "ps1 setup: merge message names the absolute target"
link_host_tool pwsh
stub_cmd npx 'exit 0'
printf '%s\n' '{"mcpServers":{"other-server":{"command":"other"}}}' > "$SANDBOX/project/.mcp.json"
out=$(run_setup_ps1 -Agent claude)
rc=$?
if [ "$rc" -eq 0 ]; then _ok "exit 0"; else _fail "expected exit 0, got $rc"; fi
assert_contains_text "setup-mcp: merged chrome-devtools into $(ps_path "$SANDBOX/project/.mcp.json")" "$out"
assert_not_contains 'merged chrome-devtools into ./' "$out"

test_case "ps1 setup: auto probes and configures markers in the resolved output directory"
link_host_tool pwsh
stub_cmd npx "exit 0"
out_dir="$SANDBOX/target"
mkdir "$out_dir"
printf "%s\n" "{\"mcpServers\":{}}" > "$out_dir/.mcp.json"
printf "%s\n" "{\"mcp\":{}}" > "$out_dir/opencode.json"
# With the probe reverted from $resolvedOutDir to ., the deliberately empty
# cwd would trigger the Claude fallback instead of configuring both markers.
out=$(run_setup_ps1 -Agent auto -OutDir "$out_dir")
rc=$?
if [ "$rc" -eq 0 ]; then _ok "exit 0"; else _fail "expected exit 0, got $rc"; fi
assert_contains "chrome-devtools" "$(cat "$out_dir/.mcp.json")"
assert_contains "chrome-devtools" "$(cat "$out_dir/opencode.json")"
if [ ! -e "$SANDBOX/project/.mcp.json" ]; then _ok "cwd was not written"; else _fail "cwd was written"; fi
if [ ! -e "$SANDBOX/project/opencode.json" ]; then _ok "cwd remained empty"; else _fail "cwd received a marker target"; fi

test_case "ps1 setup: an opencode marker beats a PATH-only claude"
link_host_tool pwsh
stub_cmd npx "exit 0"
stub_cmd claude "exit 0"
# A reverted Get-Command claude arm would select both targets; marker-only
# detection must select just the opencode marker.
printf "%s\n" "{\"mcp\":{}}" > "$SANDBOX/project/opencode.json"
out=$(run_setup_ps1 -Agent auto)
rc=$?
if [ "$rc" -eq 0 ]; then _ok "exit 0"; else _fail "expected exit 0, got $rc"; fi
assert_contains "chrome-devtools" "$(cat "$SANDBOX/project/opencode.json")"
if [ ! -e "$SANDBOX/project/.mcp.json" ]; then _ok "PATH-only claude was ignored"; else _fail "PATH-only claude was selected"; fi

test_case "ps1 setup: a PATH-only opencode does not select opencode"
link_host_tool pwsh
stub_cmd npx 'exit 0'
stub_cmd opencode 'exit 0'
out=$(run_setup_ps1 -Agent auto)
rc=$?
if [ "$rc" -eq 0 ]; then _ok "exit 0"; else _fail "expected exit 0, got $rc"; fi
if [ -f "$SANDBOX/project/.mcp.json" ]; then _ok "fallback wrote .mcp.json"; else _fail "fallback did not write .mcp.json"; fi
if [ ! -e "$SANDBOX/project/opencode.json" ]; then _ok "PATH-only opencode was ignored"; else _fail "PATH-only opencode was selected"; fi

test_case "ps1 setup: an opencode marker configures opencode"
link_host_tool pwsh
stub_cmd npx 'exit 0'
printf '%s\n' '{"mcp":{}}' > "$SANDBOX/project/opencode.json"
out=$(run_setup_ps1 -Agent auto)
rc=$?
if [ "$rc" -eq 0 ]; then _ok "exit 0"; else _fail "expected exit 0, got $rc"; fi
assert_contains 'chrome-devtools' "$(cat "$SANDBOX/project/opencode.json")"
if [ ! -e "$SANDBOX/project/.mcp.json" ]; then _ok "claude was not selected"; else _fail "claude was selected"; fi

test_case "ps1 setup: a .claude marker beats a PATH-only opencode"
link_host_tool pwsh
stub_cmd npx "exit 0"
stub_cmd opencode "exit 0"
mkdir "$SANDBOX/project/.claude"
# A reverted Get-Command opencode arm would select both targets; this marker
# case must select claude without creating an OpenCode config.
out=$(run_setup_ps1 -Agent auto)
rc=$?
if [ "$rc" -eq 0 ]; then _ok "exit 0"; else _fail "expected exit 0, got $rc"; fi
if [ -f "$SANDBOX/project/.mcp.json" ]; then _ok ".claude marker selected claude"; else _fail ".claude marker did not select claude"; fi
if [ ! -e "$SANDBOX/project/opencode.json" ]; then _ok "opencode was not selected"; else _fail "opencode was selected"; fi

test_case "ps1 setup: -NoRedact omits the redaction flag"
link_host_tool pwsh
stub_cmd npx 'exit 0'
run_setup_ps1 -Agent claude -NoRedact >/dev/null
body=$(cat "$SANDBOX/project/.mcp.json" 2>/dev/null || true)
assert_not_contains 'redactNetworkHeaders' "$body"
assert_contains 'no-performance-crux' "$body"
assert_contains 'no-file-navigations' "$body"
assert_contains 'no-usage-statistics' "$body"

test_case "ps1 setup: merges into an existing .mcp.json"
link_host_tool pwsh
stub_cmd npx 'exit 0'
printf '%s\n' '{"mcpServers":{"other-server":{"command":"other","args":["original",{"nested":[1,null,false]},null]}},"unrelated":{"keep":true,"nested":[null,{"value":"nested-value"},7],"primitive":"keep-me","number":42},"topNull":null,"topPrimitive":"plain"}' > "$SANDBOX/project/.mcp.json"
run_setup_ps1 -Agent claude >/dev/null
body=$(cat "$SANDBOX/project/.mcp.json" 2>/dev/null || true)
assert_contains 'other-server' "$body"
assert_contains 'chrome-devtools' "$body"
assert_contains 'unrelated' "$body"
assert_contains 'nested-value' "$body"
assert_contains '"topNull": null' "$body"
assert_contains '"topPrimitive": "plain"' "$body"
assert_contains '"number": 42' "$body"

test_case "ps1 setup: a global chrome-devtools-mcp is the last-resort runner, without a package spec"
link_host_tool pwsh
stub_cmd chrome-devtools-mcp 'exit 0'
out=$(run_setup_ps1 -Agent claude)
rc=$?
if [ "$rc" -eq 0 ]; then _ok "exit 0"; else _fail "expected exit 0, got $rc"; fi
body=$(tr -d ' \r\n' < "$SANDBOX/project/.mcp.json")
assert_contains_text '"command":"chrome-devtools-mcp","args":["--autoConnect"' "$body"
assert_not_contains 'chrome-devtools-mcp@' "$body"
run_setup_ps1 -Agent opencode >/dev/null
body=$(tr -d ' \r\n' < "$SANDBOX/project/opencode.json")
assert_contains_text '"command":["chrome-devtools-mcp","--autoConnect"' "$body"
assert_not_contains 'chrome-devtools-mcp@' "$body"

test_case "ps1 setup: -Runner naming the global binary omits the package spec"
link_host_tool pwsh
stub_cmd npx 'exit 0'
for runner in chrome-devtools-mcp 'C:\nodejs\chrome-devtools-mcp.cmd'; do
  rm -f "$SANDBOX/project/.mcp.json"
  run_setup_ps1 -Agent claude -Runner "$runner" >/dev/null
  body=$(tr -d ' \r\n' < "$SANDBOX/project/.mcp.json")
  assert_contains_text '"args":["--autoConnect"' "$body"
  assert_not_contains 'chrome-devtools-mcp@' "$body"
done

test_case "ps1 setup: an existing fallback entry is not replaced without -Force"
link_host_tool pwsh
stub_cmd npx 'exit 0'
for agent in claude opencode; do
  if [ "$agent" = claude ]; then f="$SANDBOX/project/.mcp.json"; key=mcpServers
  else f="$SANDBOX/project/opencode.json"; key=mcp; fi
  printf '{"%s":{"chrome-devtools":{"command":"npx","args":["-y","chrome-devtools-mcp@1.12.0","--browserUrl=http://127.0.0.1:9222"]}}}\n' "$key" > "$f"
  before=$(cat "$f")
  out=$(run_setup_ps1 -Agent "$agent")
  rc=$?
  if [ "$rc" -eq 3 ]; then _ok "exit 3"; else _fail "expected exit 3, got $rc"; fi
  assert_contains 'already has a chrome-devtools entry without --autoConnect' "$out"
  assert_contains 'pass -Force' "$out"
  if [ "$(cat "$f")" = "$before" ]; then _ok "$agent fallback entry left untouched"
  else _fail "$agent fallback entry was changed"; fi
  out=$(run_setup_ps1 -Agent "$agent" -Force)
  rc=$?
  if [ "$rc" -eq 0 ]; then _ok "exit 0"; else _fail "expected exit 0, got $rc"; fi
  body=$(cat "$f")
  assert_contains 'autoConnect' "$body"
  assert_not_contains 'browserUrl' "$body"
done

test_case "ps1 setup: a kebab-case --auto-connect entry is not taken for a fallback"
link_host_tool pwsh
stub_cmd npx 'exit 0'
printf '%s\n' '{"mcpServers":{"chrome-devtools":{"command":"npx","args":["--auto-connect"]}}}' > "$SANDBOX/project/.mcp.json"
out=$(run_setup_ps1 -Agent claude)
rc=$?
if [ "$rc" -eq 0 ]; then _ok "exit 0"; else _fail "expected exit 0, got $rc"; fi
assert_contains 'restart your agent' "$out"

test_case "ps1 setup: a lone opencode.jsonc is left for a manual merge"
link_host_tool pwsh
stub_cmd npx 'exit 0'
printf '%s\n' '{ /* mine */ "mcp": {} }' > "$SANDBOX/project/opencode.jsonc"
out=$(run_setup_ps1 -Agent auto)
rc=$?
if [ "$rc" -eq 3 ]; then _ok "exit 3"; else _fail "expected exit 3, got $rc"; fi
assert_contains 'merge this entry by hand' "$out"
assert_not_contains 'restart your agent' "$out"
if [ ! -e "$SANDBOX/project/opencode.json" ] && [ ! -e "$SANDBOX/project/.mcp.json" ]; then _ok "no second config created"; else _fail "a second config was created"; fi

test_case "ps1 setup: an entry under V2's mcp.servers is guarded and updated in place"
link_host_tool pwsh
stub_cmd npx 'exit 0'
f="$SANDBOX/project/opencode.json"
printf '%s\n' '{"mcp":{"servers":{"chrome-devtools":{"type":"local","command":["npx","--browserUrl=http://127.0.0.1:9222"]}}}}' > "$f"
out=$(run_setup_ps1 -Agent opencode)
rc=$?
if [ "$rc" -eq 3 ]; then _ok "exit 3"; else _fail "expected exit 3, got $rc"; fi
run_setup_ps1 -Agent opencode -Force >/dev/null
body=$(cat "$f")
assert_contains 'autoConnect' "$body"
assert_not_contains 'browserUrl' "$body"
n=$(printf '%s\n' "$body" | grep -c '"chrome-devtools"')
if [ "$n" -eq 1 ]; then _ok "single chrome-devtools entry"; else _fail "entry count $n"; fi

test_case "ps1 setup: writes opencode.json with a command array"
link_host_tool pwsh
stub_cmd npx 'exit 0'
run_setup_ps1 -Agent opencode >/dev/null
rc=$?
if [ "$rc" -eq 0 ]; then _ok "exit 0"; else _fail "expected exit 0, got $rc"; fi
body=$(cat "$SANDBOX/project/opencode.json" 2>/dev/null || true)
assert_contains '"local"' "$body"
assert_contains '"command": \[' "$body"
assert_contains '"npx"' "$body"
assert_contains 'autoConnect' "$body"

test_case "ps1 setup: -Channel follows the default flags in order"
link_host_tool pwsh
stub_cmd npx 'exit 0'
run_setup_ps1 -Agent claude -Channel beta >/dev/null
body=$(cat "$SANDBOX/project/.mcp.json" 2>/dev/null || true)
assert_contains 'autoConnect' "$body"
assert_contains 'redactNetworkHeaders' "$body"
assert_contains 'beta' "$body"
auto_line=$(printf '%s\n' "$body" | grep -n -- '"--autoConnect"' | sed -n '1p' | sed 's/:.*//')
redact_line=$(printf '%s\n' "$body" | grep -n -- '"--redactNetworkHeaders"' | sed -n '1p' | sed 's/:.*//')
crux_line=$(printf '%s\n' "$body" | grep -n -- '"--no-performance-crux"' | sed -n '1p' | sed 's/:.*//')
filenav_line=$(printf '%s\n' "$body" | grep -n -- '"--no-file-navigations"' | sed -n '1p' | sed 's/:.*//')
usage_line=$(printf '%s\n' "$body" | grep -n -- '"--no-usage-statistics"' | sed -n '1p' | sed 's/:.*//')
channel_line=$(printf '%s\n' "$body" | grep -n -- '"--channel"' | sed -n '1p' | sed 's/:.*//')
if [ -n "$auto_line" ] && [ -n "$redact_line" ] && [ -n "$crux_line" ] && [ -n "$filenav_line" ] &&
   [ -n "$usage_line" ] && [ -n "$channel_line" ] &&
   [ "$auto_line" -lt "$redact_line" ] && [ "$redact_line" -lt "$crux_line" ] &&
   [ "$crux_line" -lt "$filenav_line" ] && [ "$filenav_line" -lt "$usage_line" ] &&
   [ "$usage_line" -lt "$channel_line" ]; then
  _ok "default flags precede channel"
else
  _fail "default flag order was auto=$auto_line redact=$redact_line crux=$crux_line filenav=$filenav_line usage=$usage_line channel=$channel_line"
fi

test_case "ps1 setup: a bad -Agent value exits 2"
link_host_tool pwsh
out=$(run_setup_ps1 -Agent nope)
rc=$?
if [ "$rc" -eq 2 ]; then _ok "exit 2"; else _fail "expected exit 2, got $rc"; fi
assert_contains 'unknown agent' "$out"

test_case "ps1 setup: a bad -Channel value exits 2"
link_host_tool pwsh
out=$(run_setup_ps1 -Agent claude -Channel nightly)
rc=$?
if [ "$rc" -eq 2 ]; then _ok "exit 2"; else _fail "expected exit 2, got $rc"; fi
assert_contains 'invalid channel' "$out"

test_case "ps1 setup: a trailing -Agent is a usage error, not an infinite loop"
link_host_tool pwsh
out=$(run_setup_ps1_timeout 5 -Agent)
assert_contains 'rc=2' "$out"
assert_contains 'setup-mcp: -Agent requires a value' "$out"

test_case "ps1 setup: a trailing -Runner is a usage error, not an infinite loop"
link_host_tool pwsh
out=$(run_setup_ps1_timeout 5 -Runner)
assert_contains 'rc=2' "$out"
assert_contains 'setup-mcp: -Runner requires a value' "$out"

test_case "ps1 setup: a trailing -Channel is a usage error, not an infinite loop"
link_host_tool pwsh
out=$(run_setup_ps1_timeout 5 -Channel)
assert_contains 'rc=2' "$out"
assert_contains 'setup-mcp: -Channel requires a value' "$out"

test_case "ps1 setup: an unknown option exits 2"
link_host_tool pwsh
out=$(run_setup_ps1 -Bogus)
rc=$?
if [ "$rc" -eq 2 ]; then _ok "exit 2"; else _fail "expected exit 2, got $rc"; fi
assert_contains 'setup-mcp: unknown option -Bogus' "$out"

test_case "ps1 setup: a repeated option exits 2"
link_host_tool pwsh
out=$(run_setup_ps1 -Agent claude -Agent opencode)
rc=$?
if [ "$rc" -eq 2 ]; then _ok "exit 2"; else _fail "expected exit 2, got $rc"; fi
assert_contains 'setup-mcp: repeated option -Agent' "$out"

test_case "ps1 setup: every repeated option exits 2 and terminates"
link_host_tool pwsh
out=$(run_setup_ps1_timeout 5 -Runner bunx -Runner pnpm)
assert_contains 'rc=2' "$out"
out=$(run_setup_ps1_timeout 5 -Channel beta -Channel dev)
assert_contains 'rc=2' "$out"
out=$(run_setup_ps1_timeout 5 -NoRedact -NoRedact)
assert_contains 'rc=2' "$out"
out=$(run_setup_ps1_timeout 5 -Force -Force)
assert_contains 'rc=2' "$out"

test_case "ps1 setup: a repeated -OutDir is a usage error"
link_host_tool pwsh
out=$(run_setup_ps1 -Agent claude -OutDir "$SANDBOX/project" -OutDir "$SANDBOX/project")
rc=$?
if [ "$rc" -eq 2 ]; then _ok "exit 2"; else _fail "expected exit 2, got $rc"; fi
assert_contains 'setup-mcp: repeated option -OutDir' "$out"

test_case "ps1 setup: a trailing -OutDir is a usage error, not an infinite loop"
link_host_tool pwsh
out=$(run_setup_ps1_timeout 5 -Agent claude -OutDir)
assert_contains 'rc=2' "$out"

test_case "ps1 setup: an empty -OutDir value reports its parser diagnostic"
link_host_tool pwsh
out=$(run_setup_ps1 -Agent claude -OutDir "")
rc=$?
if [ "$rc" -eq 2 ]; then _ok "exit 2"; else _fail "expected exit 2, got $rc"; fi
assert_contains 'setup-mcp: -OutDir requires a value' "$out"

test_case "ps1 setup: empty and option-looking values terminate"
link_host_tool pwsh
stub_cmd npx 'exit 0'
out=$(run_setup_ps1_timeout 5 -Runner "")
assert_contains 'rc=0' "$out"
out=$(run_setup_ps1_timeout 5 -Agent "")
assert_contains 'rc=2' "$out"
out=$(run_setup_ps1_timeout 5 -Channel "")
assert_contains 'rc=2' "$out"
out=$(run_setup_ps1_timeout 5 -Runner -Agent)
assert_contains 'rc=0' "$out"

test_case "ps1 setup: -- is an unknown option"
link_host_tool pwsh
out=$(run_setup_ps1 --)
rc=$?
if [ "$rc" -eq 2 ]; then _ok "exit 2"; else _fail "expected exit 2, got $rc"; fi
assert_contains 'setup-mcp: unknown option --' "$out"

test_case "ps1 setup: -h and --help print usage and exit 0"
link_host_tool pwsh
usage='usage: setup-mcp.ps1 -Agent auto|claude|opencode [-Runner "<argv>"] [-Channel beta|dev|canary] [-OutDir <dir>] [-NoRedact] [-Force]'
out=$(run_setup_ps1 -h)
rc=$?
if [ "$rc" -eq 0 ]; then _ok "-h exits 0"; else _fail "expected -h exit 0, got $rc"; fi
if printf "%s\n" "$out" | grep -F -q -- "$usage"; then _ok "usage is exact"; else _fail "usage is not exact"; fi
assert_not_contains 'setup-mcp.sh' "$out"
out=$(run_setup_ps1 --help)
rc=$?
if [ "$rc" -eq 0 ]; then _ok "--help exits 0"; else _fail "expected --help exit 0, got $rc"; fi
if printf "%s\n" "$out" | grep -F -q -- "$usage"; then _ok "usage is exact"; else _fail "usage is not exact"; fi
assert_not_contains 'setup-mcp.sh' "$out"

test_case "ps1 setup: invalid JSON is left untouched"
link_host_tool pwsh
stub_cmd npx 'exit 0'
printf '%s\n' '{not valid json' > "$SANDBOX/project/.mcp.json"
before=$(cat "$SANDBOX/project/.mcp.json")
out=$(run_setup_ps1 -Agent claude)
rc=$?
after=$(cat "$SANDBOX/project/.mcp.json")
if [ "$rc" -eq 3 ]; then _ok "exit 3"; else _fail "expected exit 3, got $rc"; fi
assert_contains 'not valid JSON' "$out"
if [ "$before" = "$after" ]; then _ok "invalid JSON survived"; else _fail "invalid JSON was modified"; fi

test_case "ps1 setup: a failed atomic rename leaves no temp or partial file"
link_host_tool pwsh
stub_cmd npx 'exit 0'
printf '%s\n' '{"mcpServers":{"other-server":{"command":"other"}}}' > "$SANDBOX/project/.mcp.json"
before=$(cat "$SANDBOX/project/.mcp.json")
out=$(run_setup_ps1_with_move_failure claude)
rc=$?
after=$(cat "$SANDBOX/project/.mcp.json")
if [ "$rc" -eq 3 ]; then _ok "rename failure exits 3"; else _fail "expected rename failure exit 3, got $rc"; fi
assert_contains_text "setup-mcp: failed to write $(ps_path "$SANDBOX/project/.mcp.json")" "$out"
if [ "$before" = "$after" ]; then _ok "original file survived rename failure"; else _fail "original file was modified"; fi
temp_left=no
for temp in "$SANDBOX/project"/..mcp.json.tmp-*; do
  if [ -e "$temp" ]; then temp_left=yes; fi
done
if [ "$temp_left" = no ]; then _ok "temporary file was cleaned up"; else _fail "temporary file was left behind"; fi

test_case "ps1 setup: failed creates exit 3 for claude and opencode"
link_host_tool pwsh
stub_cmd npx 'exit 0'
out=$(run_setup_ps1_with_move_failure claude)
rc=$?
if [ "$rc" -eq 3 ]; then _ok "claude create failure exits 3"; else _fail "expected claude create failure exit 3, got $rc"; fi
assert_contains_text "setup-mcp: failed to write $(ps_path "$SANDBOX/project/.mcp.json")" "$out"
if [ ! -e "$SANDBOX/project/.mcp.json" ]; then _ok "claude target was not created"; else _fail "claude target was created"; fi
out=$(run_setup_ps1_with_move_failure opencode)
rc=$?
if [ "$rc" -eq 3 ]; then _ok "opencode create failure exits 3"; else _fail "expected opencode create failure exit 3, got $rc"; fi
assert_contains_text "setup-mcp: failed to write $(ps_path "$SANDBOX/project/opencode.json")" "$out"
if [ ! -e "$SANDBOX/project/opencode.json" ]; then _ok "opencode target was not created"; else _fail "opencode target was created"; fi

test_case "ps1 setup: malformed JSON root shapes fail without clobbering"
link_host_tool pwsh
stub_cmd npx 'exit 0'
printf '%s\n' '[]' > "$SANDBOX/project/.mcp.json"
before=$(cat "$SANDBOX/project/.mcp.json")
out=$(run_setup_ps1 -Agent claude)
rc=$?
after=$(cat "$SANDBOX/project/.mcp.json")
if [ "$rc" -eq 3 ]; then _ok "array root exits 3"; else _fail "expected array root exit 3, got $rc"; fi
assert_contains 'not valid JSON' "$out"
if [ "$before" = "$after" ]; then _ok "array root survived"; else _fail "array root was modified"; fi

printf '%s\n' '42' > "$SANDBOX/project/.mcp.json"
before=$(cat "$SANDBOX/project/.mcp.json")
out=$(run_setup_ps1 -Agent claude)
rc=$?
after=$(cat "$SANDBOX/project/.mcp.json")
if [ "$rc" -eq 3 ]; then _ok "primitive root exits 3"; else _fail "expected primitive root exit 3, got $rc"; fi
assert_contains 'not valid JSON' "$out"
if [ "$before" = "$after" ]; then _ok "primitive root survived"; else _fail "primitive root was modified"; fi

test_case "ps1 setup: malformed mcpServers array is replaced"
link_host_tool pwsh
stub_cmd npx 'exit 0'
printf '%s\n' '{"mcpServers":[]}' > "$SANDBOX/project/.mcp.json"
run_setup_ps1 -Agent claude >/dev/null
rc=$?
if [ "$rc" -eq 0 ]; then _ok "exit 0"; else _fail "expected exit 0, got $rc"; fi
assert_contains 'chrome-devtools' "$(cat "$SANDBOX/project/.mcp.json")"

test_case "ps1 setup: malformed mcp string is replaced"
link_host_tool pwsh
stub_cmd npx 'exit 0'
printf '%s\n' '{"mcp":"not-an-object"}' > "$SANDBOX/project/opencode.json"
run_setup_ps1 -Agent opencode >/dev/null
rc=$?
if [ "$rc" -eq 0 ]; then _ok "exit 0"; else _fail "expected exit 0, got $rc"; fi
assert_contains 'chrome-devtools' "$(cat "$SANDBOX/project/opencode.json")"

fi
