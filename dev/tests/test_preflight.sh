# shellcheck shell=sh
test_case "platform: macos is detected from uname"
stub_cmd uname 'echo Darwin'
out=$(run_preflight)
assert_kv PLATFORM macos "$out"

test_case "platform: linux is detected from uname"
stub_cmd uname 'echo Linux'
out=$(run_preflight)
assert_kv PLATFORM linux "$out"

test_case "platform: git bash reports windows"
stub_cmd uname 'echo MINGW64_NT-10.0'
out=$(run_preflight)
assert_kv PLATFORM windows "$out"

test_case "runner: npx is preferred"
stub_cmd npx 'exit 0'
stub_cmd bunx 'exit 0'
out=$(run_preflight)
assert_kv RUNNER npx "$out"
assert_kv RUNNER_CMD "npx -y" "$out"

test_case "runner: bunx is used when npx is absent"
stub_cmd bunx 'exit 0'
out=$(run_preflight)
assert_kv RUNNER bunx "$out"
assert_kv RUNNER_CMD "bunx" "$out"

test_case "runner: pnpm dlx is used when npx and bunx are absent"
stub_cmd pnpm 'exit 0'
out=$(run_preflight)
assert_kv RUNNER pnpm-dlx "$out"
assert_kv RUNNER_CMD "pnpm dlx" "$out"

test_case "runner: a global chrome-devtools-mcp is the last resort"
stub_cmd chrome-devtools-mcp 'exit 0'
out=$(run_preflight)
assert_kv RUNNER global "$out"

test_case "verdict: no runner at all is NODE_MISSING"
out=$(run_preflight)
assert_kv RUNNER none "$out"
assert_status NODE_MISSING "$out"
expected_keys='PLATFORM
RUNNER
RUNNER_CMD
CHROME_PATH
CHROME_CHANNEL
CHROME_VERSION
CHROME_MAJOR
CHROME_OK
USER_DATA_DIR
CHROME_RUNNING
DEBUG_PORT
DEBUG_REACHABLE
MCP_CONFIG_FILE
MCP_CONFIGURED
STATUS'
actual_keys=$(printf '%s\n' "$out" | sed 's/=.*//')
if [ "$actual_keys" = "$expected_keys" ]; then
  _ok 'NODE_MISSING keys are ordered and unique'
else
  _fail "NODE_MISSING key order mismatch: $actual_keys"
fi

# fake_chrome PATH VERSION_OUTPUT — create an executable that prints a version line
fake_chrome() {
  mkdir -p "$(dirname "$1")"
  printf '#!/bin/sh\nprintf "%%s\\n" "%s"\n' "$2" > "$1"
  chmod +x "$1"
}

test_case "chrome: macos stable is found with its profile dir"
stub_cmd uname 'echo Darwin'
stub_cmd npx 'exit 0'
fake_chrome "$CHROMEAGENT_ROOT/Applications/Google Chrome.app/Contents/MacOS/Google Chrome" "Google Chrome 145.0.7300.20"
out=$(run_preflight)
assert_kv CHROME_CHANNEL stable "$out"
assert_kv CHROME_VERSION "145.0.7300.20" "$out"
assert_kv CHROME_MAJOR 145 "$out"
assert_kv CHROME_OK yes "$out"
assert_kv USER_DATA_DIR "$HOME/Library/Application Support/Google/Chrome" "$out"

test_case "chrome: macos beta is found when stable is absent, with the beta profile dir"
stub_cmd uname 'echo Darwin'
stub_cmd npx 'exit 0'
fake_chrome "$CHROMEAGENT_ROOT/Applications/Google Chrome Beta.app/Contents/MacOS/Google Chrome Beta" "Google Chrome 146.0.7400.1 beta"
out=$(run_preflight)
assert_kv CHROME_CHANNEL beta "$out"
assert_kv USER_DATA_DIR "$HOME/Library/Application Support/Google/Chrome Beta" "$out"

test_case "chrome: stable wins over beta when both are installed"
stub_cmd uname 'echo Darwin'
stub_cmd npx 'exit 0'
fake_chrome "$CHROMEAGENT_ROOT/Applications/Google Chrome.app/Contents/MacOS/Google Chrome" "Google Chrome 145.0.7300.20"
fake_chrome "$CHROMEAGENT_ROOT/Applications/Google Chrome Beta.app/Contents/MacOS/Google Chrome Beta" "Google Chrome 146.0.7400.1 beta"
out=$(run_preflight)
assert_kv CHROME_CHANNEL stable "$out"

test_case "chrome: macos stable in home applications beats beta in root applications"
stub_cmd uname 'echo Darwin'
stub_cmd npx 'exit 0'
fake_chrome "$CHROMEAGENT_ROOT/Applications/Google Chrome Beta.app/Contents/MacOS/Google Chrome Beta" "Google Chrome 146.0.7400.1 beta"
fake_chrome "$HOME/Applications/Google Chrome.app/Contents/MacOS/Google Chrome" "Google Chrome 145.0.7300.20"
out=$(run_preflight)
assert_kv CHROME_CHANNEL stable "$out"
assert_kv USER_DATA_DIR "$HOME/Library/Application Support/Google/Chrome" "$out"

test_case "chrome: linux stable is found on PATH with the xdg profile dir"
stub_cmd uname 'echo Linux'
stub_cmd npx 'exit 0'
stub_cmd google-chrome-stable 'echo "Google Chrome 144.0.7100.5"'
out=$(run_preflight)
assert_kv CHROME_CHANNEL stable "$out"
assert_kv CHROME_MAJOR 144 "$out"
assert_kv USER_DATA_DIR "$HOME/.config/google-chrome" "$out"

test_case "chrome: linux chromium snap is found with its snap profile dir"
stub_cmd uname 'echo Linux'
stub_cmd npx 'exit 0'
fake_chrome "$CHROMEAGENT_ROOT/snap/bin/chromium" "Chromium 145.0.7300.0 snap"
out=$(run_preflight)
assert_kv CHROME_CHANNEL chromium "$out"
assert_kv USER_DATA_DIR "$HOME/snap/chromium/common/chromium" "$out"

test_case "verdict: no chrome anywhere is CHROME_MISSING"
stub_cmd uname 'echo Darwin'
stub_cmd npx 'exit 0'
out=$(run_preflight)
assert_kv CHROME_PATH none "$out"
assert_kv CHROME_CHANNEL none "$out"
assert_status CHROME_MISSING "$out"

test_case "verdict: chrome 143 is CHROME_TOO_OLD"
stub_cmd uname 'echo Darwin'
stub_cmd npx 'exit 0'
fake_chrome "$CHROMEAGENT_ROOT/Applications/Google Chrome.app/Contents/MacOS/Google Chrome" "Google Chrome 143.0.7000.1"
out=$(run_preflight)
assert_kv CHROME_MAJOR 143 "$out"
assert_kv CHROME_OK no "$out"
assert_status CHROME_TOO_OLD "$out"

test_case "chrome: an unparseable version is major 0 and too old"
stub_cmd uname 'echo Darwin'
stub_cmd npx 'exit 0'
fake_chrome "$CHROMEAGENT_ROOT/Applications/Google Chrome.app/Contents/MacOS/Google Chrome" "no version here"
out=$(run_preflight)
assert_kv CHROME_VERSION unknown "$out"
assert_kv CHROME_MAJOR 0 "$out"
assert_kv CHROME_OK no "$out"
assert_status CHROME_TOO_OLD "$out"

# ready_chrome — a sandbox with a runner and a modern Chrome, macOS table
ready_chrome() {
  stub_cmd uname 'echo Darwin'
  stub_cmd npx 'exit 0'
  fake_chrome "$CHROMEAGENT_ROOT/Applications/Google Chrome.app/Contents/MacOS/Google Chrome" "Google Chrome 145.0.7300.20"
}

write_mcp_json() {
  # write_mcp_json PATH
  mkdir -p "$(dirname "$1")"
  cat > "$1" <<'JSON'
{
  "mcpServers": {
    "chrome-devtools": {
      "command": "npx",
      "args": ["-y", "chrome-devtools-mcp@latest", "--autoConnect", "--redactNetworkHeaders"]
    }
  }
}
JSON
}

test_case "config: an unconfigured project is NOT_CONFIGURED"
ready_chrome
out=$(run_preflight)
assert_kv MCP_CONFIGURED no "$out"
assert_kv MCP_CONFIG_FILE none "$out"
assert_status NOT_CONFIGURED "$out"

test_case "config: project .mcp.json with autoConnect is detected"
ready_chrome
write_mcp_json "$SANDBOX/project/.mcp.json"
out=$(run_preflight)
assert_kv MCP_CONFIGURED yes "$out"
assert_contains "MCP_CONFIG_FILE=.*\.mcp\.json" "$out"
assert_not_contains "STATUS=NOT_CONFIGURED" "$out"

test_case "config: wrongly-cased autoConnect is not detected"
ready_chrome
cat > "$SANDBOX/project/.mcp.json" <<'JSON'
{"mcpServers":{"chrome-devtools":{"command":"npx","args":["--autoconnect"]}}}
JSON
out=$(run_preflight)
assert_kv MCP_CONFIGURED no "$out"
assert_status NOT_CONFIGURED "$out"

test_case "config: the kebab-case --auto-connect counts, and the negated flag does not"
ready_chrome
printf '%s\n' '{"mcpServers":{"chrome-devtools":{"command":"npx","args":["chrome-devtools-mcp@latest","--auto-connect"]}}}' > "$SANDBOX/project/.mcp.json"
assert_kv MCP_CONFIGURED yes "$(run_preflight)"
for flag in --no-autoConnect --no-auto-connect; do
  printf '{"mcpServers":{"chrome-devtools":{"command":"npx","args":["chrome-devtools-mcp@latest","%s"]}}}\n' "$flag" > "$SANDBOX/project/.mcp.json"
  assert_kv MCP_CONFIGURED no "$(run_preflight)"
done

test_case "config: opencode.jsonc is detected in the project and in the global directory"
ready_chrome
printf '%s\n' '{' '  // drives my browser' '  "mcp":{"chrome-devtools":{"type":"local","command":["npx","chrome-devtools-mcp@latest","--autoConnect"]}},' '}' > "$SANDBOX/project/opencode.jsonc"
assert_kv MCP_CONFIG_FILE ./opencode.jsonc "$(run_preflight)"
mkdir -p "$HOME/.config/opencode"
mv "$SANDBOX/project/opencode.jsonc" "$HOME/.config/opencode/opencode.jsonc"
assert_kv MCP_CONFIG_FILE "$HOME/.config/opencode/opencode.jsonc" "$(run_preflight)"

test_case "config: under Claude Code another agent's config does not count"
ready_chrome
mkdir -p "$HOME/.config/opencode"
write_mcp_json "$HOME/.config/opencode/opencode.json"
for f in opencode.json opencode.jsonc .cursor/mcp.json .vscode/mcp.json; do write_mcp_json "$SANDBOX/project/$f"; done
out=$(CLAUDECODE=1 run_preflight)
assert_kv MCP_CONFIG_FILE none "$out"
assert_status NOT_CONFIGURED "$out"
write_mcp_json "$SANDBOX/project/.mcp.json"
assert_kv MCP_CONFIG_FILE ./.mcp.json "$(CLAUDECODE=1 run_preflight)"

# write_channel_json CHANNEL_ARGS — a .mcp.json whose chrome-devtools entry ends
# with CHANNEL_ARGS, beside another server with a --channel of its own.
write_channel_json() {
  printf '{"mcpServers":{"chrome-devtools":{"command":"npx","args":["-y","chrome-devtools-mcp@latest","--autoConnect"%s]},\n"other":{"command":"x","args":["--channel","dev"]}}}\n' "$1" > "$SANDBOX/project/.mcp.json"
}
beta_chrome() {
  fake_chrome "$CHROMEAGENT_ROOT/Applications/Google Chrome Beta.app/Contents/MacOS/Google Chrome Beta" "Google Chrome 146.0.7400.1 beta"
}

test_case "config: the configured channel is the one probed"
ready_chrome
beta_chrome
stub_cmd pgrep 'case "$2" in *Beta*) exit 0 ;; esac; exit 1'
for args in ', "--channel",\n "beta"' ', "--channel=beta"'; do
  write_channel_json "$(printf "$args")"
  out=$(run_preflight)
  assert_kv CHROME_CHANNEL beta "$out"
  assert_kv CHROME_RUNNING yes "$out"
  assert_kv MCP_CONFIGURED yes "$out"
done
write_channel_json ''
assert_kv CHROME_CHANNEL stable "$(run_preflight)"

test_case "config: an entry for a channel that is not installed does not count"
stub_cmd uname 'echo Darwin'
stub_cmd npx 'exit 0'
beta_chrome
write_channel_json ''
out=$(run_preflight)
assert_kv CHROME_CHANNEL beta "$out"
assert_kv MCP_CONFIG_FILE ./.mcp.json "$out"
assert_kv MCP_CONFIGURED no "$out"
assert_status NOT_CONFIGURED "$out"

test_case "config: .vscode/mcp.json is detected"
ready_chrome
write_mcp_json "$SANDBOX/project/.vscode/mcp.json"
out=$(run_preflight)
assert_kv MCP_CONFIGURED yes "$out"

test_case "config: .cursor/mcp.json is detected"
ready_chrome
write_mcp_json "$SANDBOX/project/.cursor/mcp.json"
out=$(run_preflight)
assert_kv MCP_CONFIGURED yes "$out"

test_case "config: a chrome-devtools entry without autoConnect does not count"
ready_chrome
mkdir -p "$SANDBOX/project"
cat > "$SANDBOX/project/.mcp.json" <<'JSON'
{"mcpServers":{"chrome-devtools":{"command":"npx","args":["-y","chrome-devtools-mcp@latest","--isolated"]}}}
JSON
out=$(run_preflight)
assert_kv MCP_CONFIGURED no "$out"
assert_status NOT_CONFIGURED "$out"

# write_claude_json PATH SERVERS_JSON PROJECTS_JSON — a Claude Code ~/.claude.json
write_claude_json() {
  mkdir -p "$(dirname "$1")"
  printf '{"numStartups":3,"mcpServers":%s,"projects":%s}\n' "$2" "$3" > "$1"
}
cdm_server='{"chrome-devtools":{"type":"stdio","command":"npx","args":["-y","chrome-devtools-mcp@latest","--autoConnect"]}}'

test_case "config: a user-scope server in ~/.claude.json is detected"
ready_chrome
link_host_tool node
write_claude_json "$HOME/.claude.json" "$cdm_server" '{}'
out=$(run_preflight)
assert_kv MCP_CONFIGURED yes "$out"
assert_kv MCP_CONFIG_FILE "$HOME/.claude.json" "$out"

test_case "config: a local-scope server for this project in ~/.claude.json is detected"
ready_chrome
link_host_tool node
project_dir=$(cd "$SANDBOX/project" && { pwd -W 2>/dev/null || pwd; })  # pwd -W: the D:/... form Claude Code writes on Windows
write_claude_json "$HOME/.claude.json" '{}' "{\"$project_dir\":{\"mcpServers\":$cdm_server}}"
out=$(run_preflight)
assert_kv MCP_CONFIGURED yes "$out"
assert_kv MCP_CONFIG_FILE "$HOME/.claude.json" "$out"

test_case "config: another project's local-scope server in ~/.claude.json does not count"
ready_chrome
link_host_tool node
write_claude_json "$HOME/.claude.json" '{}' "{\"/some/other/project\":{\"mcpServers\":$cdm_server}}"
out=$(run_preflight)
assert_kv MCP_CONFIGURED no "$out"
assert_status NOT_CONFIGURED "$out"

test_case "config: a user-scope server without autoConnect does not count"
ready_chrome
link_host_tool node
write_claude_json "$HOME/.claude.json" '{"chrome-devtools":{"command":"npx","args":["chrome-devtools-mcp@latest","--isolated"]}}' '{}'
out=$(run_preflight)
assert_kv MCP_CONFIGURED no "$out"

test_case "config: the channel of a server in ~/.claude.json is honoured"
ready_chrome
beta_chrome
link_host_tool node
write_claude_json "$HOME/.claude.json" '{"chrome-devtools":{"command":"npx","args":["chrome-devtools-mcp@latest","--autoConnect","--channel","beta"]}}' '{}'
out=$(run_preflight)
assert_kv CHROME_CHANNEL beta "$out"
assert_kv MCP_CONFIGURED yes "$out"

test_case "config: CLAUDE_CONFIG_DIR relocates ~/.claude.json"
ready_chrome
link_host_tool node
write_claude_json "$SANDBOX/claude-config/.claude.json" "$cdm_server" '{}'
out=$(CLAUDE_CONFIG_DIR="$SANDBOX/claude-config" run_preflight)
assert_kv MCP_CONFIGURED yes "$out"
assert_kv MCP_CONFIG_FILE "$SANDBOX/claude-config/.claude.json" "$out"

test_case "config: ~/.claude.json is not consulted without node"
ready_chrome
write_claude_json "$HOME/.claude.json" "$cdm_server" '{}'
out=$(run_preflight)
assert_kv MCP_CONFIGURED no "$out"

test_case "config: an unparseable ~/.claude.json is ignored"
ready_chrome
link_host_tool node
printf '%s\n' '{"mcpServers": chrome-devtools autoConnect' > "$HOME/.claude.json"
out=$(run_preflight)
assert_kv MCP_CONFIGURED no "$out"
assert_status NOT_CONFIGURED "$out"

# install_plugin CONFIG_DIR — lay the plugin out the way a Claude Code plugin
# install does, under CONFIG_DIR/plugins/cache/<marketplace>/<plugin>/<version>/,
# and print that root.
install_plugin() {
  ip_root="$1/plugins/cache/chromeagent-skill/chromeagent/1.0.0"
  mkdir -p "$ip_root/.claude-plugin" "$ip_root/skills/chromeagent"
  cp "$REPO_ROOT/.claude-plugin/plugin.json" "$ip_root/.claude-plugin/"
  cp -R "$REPO_ROOT/skills/chromeagent/scripts" "$ip_root/skills/chromeagent/"
  printf '%s\n' "$ip_root"
}

test_case "config: under Claude Code an installed plugin's manifest provides the server"
ready_chrome
plugin=$(install_plugin "$HOME/.claude")
out=$(cd "$SANDBOX/project" && CLAUDECODE=1 sh "$plugin/skills/chromeagent/scripts/preflight.sh" 2>/dev/null)
assert_kv MCP_CONFIGURED yes "$out"
assert_kv MCP_CONFIG_FILE "$(cd "$plugin" && pwd)/.claude-plugin/plugin.json" "$out"

test_case "config: an installed plugin is found under CLAUDE_CONFIG_DIR"
ready_chrome
mkdir -p "$SANDBOX/cfg"
plugin=$(install_plugin "$SANDBOX/cfg")
out=$(cd "$SANDBOX/project" && CLAUDECODE=1 CLAUDE_CONFIG_DIR="$SANDBOX/cfg" sh "$plugin/skills/chromeagent/scripts/preflight.sh" 2>/dev/null)
assert_kv MCP_CONFIGURED yes "$out"

test_case "config: a clone's plugin manifest does not count under Claude Code"
ready_chrome
mkdir -p "$HOME/.claude/plugins"
out=$(CLAUDECODE=1 run_preflight)
assert_kv MCP_CONFIGURED no "$out"
assert_status NOT_CONFIGURED "$out"

test_case "config: the plugin manifest does not count outside Claude Code"
ready_chrome
out=$(run_preflight)
assert_kv MCP_CONFIGURED no "$out"
assert_status NOT_CONFIGURED "$out"

test_case "config: a copied skill has no plugin manifest to count"
ready_chrome
mkdir -p "$SANDBOX/skill"
cp -R "$REPO_ROOT/skills/chromeagent/scripts" "$SANDBOX/skill/"
out=$(cd "$SANDBOX/project" && CLAUDECODE=1 sh "$SANDBOX/skill/scripts/preflight.sh" 2>/dev/null)
assert_kv MCP_CONFIGURED no "$out"

# configured_chrome — runner + modern chrome + a project .mcp.json
configured_chrome() {
  ready_chrome
  write_mcp_json "$SANDBOX/project/.mcp.json"
}

profile_dir() { printf '%s/Library/Application Support/Google/Chrome\n' "$HOME"; }
port_file() {
  mkdir -p "$(profile_dir)"
  printf '9333\n/devtools/browser/abc\n' > "$(profile_dir)/DevToolsActivePort"
}

test_case "runtime: no chrome process is CHROME_NOT_RUNNING"
configured_chrome
stub_cmd pgrep 'exit 1'
out=$(run_preflight)
assert_kv CHROME_RUNNING no "$out"
assert_status CHROME_NOT_RUNNING "$out"

test_case "runtime: running chrome with no debug endpoint is NEEDS_OPT_IN"
configured_chrome
stub_cmd pgrep 'echo 4321'
stub_cmd curl 'printf 000; exit 7'
out=$(run_preflight)
assert_kv CHROME_RUNNING yes "$out"
assert_kv DEBUG_REACHABLE no "$out"
assert_status NEEDS_OPT_IN "$out"

test_case "runtime: a reachable endpoint on the port-file port is READY"
configured_chrome
mkdir -p "$(profile_dir)"
printf '9333\n/devtools/browser/abc\n' > "$(profile_dir)/DevToolsActivePort"
stub_cmd pgrep 'echo 4321'
stub_cmd curl 'printf 200'
out=$(run_preflight)
assert_kv DEBUG_PORT 9333 "$out"
assert_kv DEBUG_REACHABLE yes "$out"
assert_status READY "$out"

test_case "runtime: an answer on 9222 with no port file is some other program, not READY"
configured_chrome
stub_cmd pgrep 'echo 4321'
stub_cmd curl 'printf 200'
out=$(run_preflight)
assert_kv DEBUG_PORT 9222 "$out"
assert_kv DEBUG_REACHABLE yes "$out"
assert_status NEEDS_OPT_IN "$out"

test_case "runtime: no http client plus a port file is READY with unknown reachability"
configured_chrome
mkdir -p "$(profile_dir)"
printf '9333\n' > "$(profile_dir)/DevToolsActivePort"
stub_cmd pgrep 'echo 4321'
out=$(run_preflight)
assert_kv DEBUG_REACHABLE unknown "$out"
assert_status READY "$out"

test_case "runtime: no http client and no port file is NEEDS_OPT_IN"
configured_chrome
mkdir -p "$(profile_dir)"
printf '9333\n' > "$(profile_dir)/DevToolsActivePort"
stub_cmd pgrep 'echo 4321'
with_port_file=$(run_preflight)
assert_kv DEBUG_PORT 9333 "$with_port_file"
assert_status READY "$with_port_file"
rm -f "$(profile_dir)/DevToolsActivePort"
out=$(run_preflight)
assert_kv DEBUG_PORT 9222 "$out"
assert_kv DEBUG_REACHABLE unknown "$out"
assert_status NEEDS_OPT_IN "$out"

# The probe must reach 127.0.0.1 directly. curl, wget and PowerShell all honour
# http_proxy for a loopback URL, so a proxied host would let an unrelated server
# answer for Chrome. These stubs answer only when the proxy environment is clear.
proxy_env() { http_proxy=http://192.0.2.9:8080 HTTP_PROXY=$http_proxy; export http_proxy HTTP_PROXY; }
proxy_sensitive='if [ -n "${http_proxy:-}${HTTP_PROXY:-}${all_proxy:-}${ALL_PROXY:-}" ]; then'

test_case "runtime: curl probes the port directly when a proxy is configured"
configured_chrome
port_file
proxy_env
stub_cmd pgrep 'echo 4321'
stub_cmd curl "$proxy_sensitive printf 000; exit 5; fi; printf 200"
out=$(run_preflight)
unset http_proxy HTTP_PROXY
assert_kv DEBUG_REACHABLE yes "$out"
assert_status READY "$out"

test_case "runtime: wget probes the port directly when a proxy is configured"
configured_chrome
port_file
proxy_env
stub_cmd pgrep 'echo 4321'
stub_cmd wget "$proxy_sensitive exit 4; fi; exit 0"
out=$(run_preflight)
unset http_proxy HTTP_PROXY
assert_kv DEBUG_REACHABLE yes "$out"
assert_status READY "$out"
# A GNU build advertises --no-proxy on its help screen; a BusyBox build does not
# and rejects the flag. no_proxy_exit CODE builds a stub clause exiting CODE when
# the probe passed --no-proxy.
gnu_wget_help='if [ "$1" = --help ]; then echo "  --no-proxy   explicitly turn off proxy"; exit 0; fi'
busybox_wget_help='if [ "$1" = --help ]; then echo "Usage: wget [-cqS] [-O FILE] URL"; exit 1; fi'
no_proxy_exit() { printf 'case " $* " in *" --no-proxy "*) exit %s ;; esac' "$1"; }

test_case "runtime: wget bypasses a wgetrc proxy that survives the environment"
configured_chrome
port_file
stub_cmd pgrep 'echo 4321'
# The proxy answers 200 for everything; chrome itself is dead. Only --no-proxy
# reaches the real loopback, so anything else is a false READY.
stub_cmd wget "$gnu_wget_help; $(no_proxy_exit 4); exit 0"
out=$(run_preflight)
assert_kv DEBUG_REACHABLE no "$out"
assert_status NEEDS_OPT_IN "$out"

test_case "runtime: wget without --no-proxy support still probes via the environment"
configured_chrome
port_file
stub_cmd pgrep 'echo 4321'
stub_cmd wget "$busybox_wget_help; $(no_proxy_exit 3); $proxy_sensitive exit 4; fi; exit 0"
out=$(run_preflight)
assert_kv DEBUG_REACHABLE yes "$out"
assert_status READY "$out"

test_case "precedence: an old chrome outranks a missing config"
stub_cmd uname 'echo Darwin'
stub_cmd npx 'exit 0'
fake_chrome "$CHROMEAGENT_ROOT/Applications/Google Chrome.app/Contents/MacOS/Google Chrome" "Google Chrome 143.0.7000.1"
out=$(run_preflight)
assert_status CHROME_TOO_OLD "$out"

test_case "contract: a READY run prints every documented key exactly once"
configured_chrome
mkdir -p "$(profile_dir)"
printf '9333\n' > "$(profile_dir)/DevToolsActivePort"
stub_cmd pgrep 'echo 4321'
stub_cmd curl 'printf 200'
out=$(run_preflight)
for k in PLATFORM RUNNER RUNNER_CMD CHROME_PATH CHROME_CHANNEL CHROME_VERSION CHROME_MAJOR \
         CHROME_OK USER_DATA_DIR CHROME_RUNNING DEBUG_PORT DEBUG_REACHABLE MCP_CONFIG_FILE \
         MCP_CONFIGURED STATUS; do
  n=$(printf '%s\n' "$out" | grep -c "^$k=")
  if [ "$n" -eq 1 ]; then _ok "$k printed once"; else _fail "$k printed $n times"; fi
done

test_case "runtime: a malformed port file falls back and needs opt-in"
configured_chrome
mkdir -p "$(profile_dir)"
printf 'not-a-port\n' > "$(profile_dir)/DevToolsActivePort"
stub_cmd pgrep 'echo 4321'
out=$(run_preflight)
assert_kv DEBUG_PORT 9222 "$out"
assert_kv DEBUG_REACHABLE unknown "$out"
assert_status NEEDS_OPT_IN "$out"

test_case "runtime: an opt-in websocket endpoint with a port file is READY"
configured_chrome
mkdir -p "$(profile_dir)"
printf '9333\n/devtools/browser/abc\n' > "$(profile_dir)/DevToolsActivePort"
stub_cmd pgrep 'echo 4321'
stub_cmd curl 'printf 404; exit 22'
out=$(run_preflight)
assert_kv DEBUG_PORT 9333 "$out"
assert_kv DEBUG_REACHABLE optin "$out"
assert_status READY "$out"

test_case "runtime: a non-200 answer with no port file is NEEDS_OPT_IN"
configured_chrome
stub_cmd pgrep 'echo 4321'
stub_cmd curl 'printf 404; exit 22'
out=$(run_preflight)
assert_kv DEBUG_PORT 9222 "$out"
assert_kv DEBUG_REACHABLE optin "$out"
assert_status NEEDS_OPT_IN "$out"

test_case "runtime: a refused connection is NEEDS_OPT_IN even with a port file"
configured_chrome
mkdir -p "$(profile_dir)"
printf '9333\n/devtools/browser/abc\n' > "$(profile_dir)/DevToolsActivePort"
stub_cmd pgrep 'echo 4321'
stub_cmd curl 'printf 000; exit 7'
out=$(run_preflight)
assert_kv DEBUG_REACHABLE no "$out"
assert_status NEEDS_OPT_IN "$out"

test_case "runtime: a 500 from a squatter on the port is treated as optin"
configured_chrome
mkdir -p "$(profile_dir)"
printf '9333\n' > "$(profile_dir)/DevToolsActivePort"
stub_cmd pgrep 'echo 4321'
stub_cmd curl 'printf 500; exit 22'
out=$(run_preflight)
assert_kv DEBUG_REACHABLE optin "$out"
assert_status READY "$out"

test_case "runtime: wget maps a server error response to optin"
configured_chrome
mkdir -p "$(profile_dir)"
printf '9333\n' > "$(profile_dir)/DevToolsActivePort"
stub_cmd pgrep 'echo 4321'
stub_cmd wget 'exit 8'
out=$(run_preflight)
assert_kv DEBUG_REACHABLE optin "$out"
assert_status READY "$out"

test_case "runtime: wget maps a clean fetch to yes and a transport failure to no"
configured_chrome
port_file
stub_cmd pgrep 'echo 4321'
stub_cmd wget 'exit 0'
out=$(run_preflight)
assert_kv DEBUG_REACHABLE yes "$out"
assert_status READY "$out"
stub_cmd wget 'exit 4'
out=$(run_preflight)
assert_kv DEBUG_REACHABLE no "$out"
assert_status NEEDS_OPT_IN "$out"

test_case "runtime: node maps a non-200 answer to optin"
configured_chrome
mkdir -p "$(profile_dir)"
printf '9333\n' > "$(profile_dir)/DevToolsActivePort"
stub_cmd pgrep 'echo 4321'
stub_cmd node 'exit 3'
out=$(run_preflight)
assert_kv DEBUG_REACHABLE optin "$out"
assert_status READY "$out"

test_case "runtime: node maps a 200 to yes and an error to no"
configured_chrome
port_file
stub_cmd pgrep 'echo 4321'
stub_cmd node 'exit 0'
out=$(run_preflight)
assert_kv DEBUG_REACHABLE yes "$out"
assert_status READY "$out"
stub_cmd node 'exit 1'
out=$(run_preflight)
assert_kv DEBUG_REACHABLE no "$out"
assert_status NEEDS_OPT_IN "$out"

# fake_ps CMDLINE... — a process table the pgrep stub matches its -f pattern against,
# the way real pgrep matches a full command line.
fake_ps() {
  : > "$SANDBOX/proctable"
  for line do printf '%s\n' "$line" >> "$SANDBOX/proctable"; done
  stub_cmd pgrep 'shift; grep -E -- "$1" "'"$SANDBOX"'/proctable" >/dev/null || exit 1'
}

test_case "runtime: another chromium browser is not mistaken for chrome"
configured_chrome
fake_ps '/Applications/Brave Browser.app/Contents/Frameworks/Brave Browser Framework.framework/Versions/151.1.93.132/Helpers/chrome_crashpad_handler --database=/tmp'
out=$(run_preflight)
assert_kv CHROME_RUNNING no "$out"
assert_status CHROME_NOT_RUNNING "$out"

test_case "runtime: an unrelated process naming chrome is not a running chrome"
configured_chrome
fake_ps 'node /Users/x/.npm/_npx/abc/node_modules/chrome-devtools-mcp/build/src/index.js --autoConnect' \
        'node /opt/tool/server.mjs --cwd /Volumes/R/projects/chromeagent-skill'
out=$(run_preflight)
assert_kv CHROME_RUNNING no "$out"
assert_status CHROME_NOT_RUNNING "$out"

test_case "runtime: the ps fallback is as discriminating as pgrep"
configured_chrome
stub_cmd ps 'printf "%s\n" "/Applications/Brave Browser.app/Contents/Frameworks/Helpers/chrome_crashpad_handler"'
out=$(run_preflight)
assert_kv CHROME_RUNNING no "$out"

test_case "runtime: the ps fallback still finds the real chrome binary"
configured_chrome
stub_cmd ps "printf '%s\n' '$CHROMEAGENT_ROOT/Applications/Google Chrome.app/Contents/MacOS/Google Chrome'"
out=$(run_preflight)
assert_kv CHROME_RUNNING yes "$out"

test_case "runtime: the real chrome binary is still detected as running"
configured_chrome
fake_ps "$CHROMEAGENT_ROOT/Applications/Google Chrome.app/Contents/MacOS/Google Chrome" \
        '/Applications/Brave Browser.app/Contents/MacOS/Brave Browser'
stub_cmd curl 'printf 000; exit 7'
out=$(run_preflight)
assert_kv CHROME_RUNNING yes "$out"
assert_status NEEDS_OPT_IN "$out"

test_case "runtime: linux chrome is found by the binary its launcher execs"
stub_cmd uname 'echo Linux'
stub_cmd npx 'exit 0'
stub_cmd google-chrome-stable 'echo "Google Chrome 145.0.7300.20"'
fake_ps "$CHROMEAGENT_ROOT/opt/google/chrome/chrome --type=zygote"
assert_kv CHROME_RUNNING yes "$(run_preflight)"
fake_ps "$CHROMEAGENT_ROOT/opt/google/chrome/chrome_crashpad_handler --monitor-self" \
        "$CHROMEAGENT_ROOT/opt/google/chrome-beta/chrome" \
        '/opt/brave.com/brave/brave'
assert_kv CHROME_RUNNING no "$(run_preflight)"

test_case "runtime: the ps fallback finds the linux binary too"
stub_cmd uname 'echo Linux'
stub_cmd npx 'exit 0'
stub_cmd google-chrome-beta 'echo "Google Chrome 146.0.7400.1 beta"'
stub_cmd ps "echo ' 4321 ?  Sl  0:01 $CHROMEAGENT_ROOT/opt/google/chrome-beta/chrome'"
out=$(run_preflight)
assert_kv CHROME_CHANNEL beta "$out"
assert_kv CHROME_RUNNING yes "$out"

# runnerless_chrome — a modern Chrome at the macOS stable path and, deliberately,
# no runner stub: the state the Windows report was filed from.
runnerless_chrome() {
  stub_cmd uname 'echo Darwin'
  fake_chrome "$CHROMEAGENT_ROOT/Applications/Google Chrome.app/Contents/MacOS/Google Chrome" \
    "Google Chrome 145.0.7300.20"
}

test_case "chrome: a missing runner does not blank the chrome fields"
runnerless_chrome
out=$(run_preflight)
assert_kv RUNNER none "$out"
assert_status NODE_MISSING "$out"
assert_kv CHROME_PATH "$CHROMEAGENT_ROOT/Applications/Google Chrome.app/Contents/MacOS/Google Chrome" "$out"
assert_kv CHROME_CHANNEL stable "$out"
assert_kv CHROME_VERSION "145.0.7300.20" "$out"
assert_kv CHROME_MAJOR 145 "$out"
assert_kv CHROME_OK yes "$out"
assert_kv USER_DATA_DIR "$(profile_dir)" "$out"

test_case "precedence: a missing runner still outranks a configured project"
runnerless_chrome
write_mcp_json "$SANDBOX/project/.mcp.json"
out=$(run_preflight)
assert_kv MCP_CONFIGURED yes "$out"
assert_kv CHROME_OK yes "$out"
assert_status NODE_MISSING "$out"

test_case "runtime: the port file is read even when no runner is installed"
runnerless_chrome
mkdir -p "$(profile_dir)"
printf '9333\n/devtools/browser/abc\n' > "$(profile_dir)/DevToolsActivePort"
stub_cmd pgrep 'echo 4321'
stub_cmd curl 'printf 404; exit 22'
out=$(run_preflight)
assert_kv DEBUG_PORT 9333 "$out"
assert_kv DEBUG_REACHABLE optin "$out"
assert_status NODE_MISSING "$out"

test_case "chrome: the windows user data dir uses one separator convention"
stub_cmd uname 'echo MINGW64_NT-10.0'
unset ProgramFiles 2>/dev/null || true
LOCALAPPDATA='C:\Users\Alice\AppData\Local'
export LOCALAPPDATA
fake_chrome "${CHROMEAGENT_ROOT}C:/Program Files/Google/Chrome/Application/chrome.exe" "x"
out=$(run_preflight)
assert_kv CHROME_PATH "${CHROMEAGENT_ROOT}C:/Program Files/Google/Chrome/Application/chrome.exe" "$out"
assert_kv USER_DATA_DIR 'C:/Users/Alice/AppData/Local/Google/Chrome/User Data' "$out"
if printf '%s\n' "$out" | grep '^USER_DATA_DIR=' | grep -q '\\'; then
  _fail "USER_DATA_DIR contains a backslash"
else
  _ok "USER_DATA_DIR has no backslash"
fi
unset LOCALAPPDATA

test_case "chrome: the windows version lookup survives a quote in the path"
stub_cmd uname 'echo MINGW64_NT-10.0'
stub_cmd npx 'exit 0'
ProgramFiles="C:/Program Files/O'Brien"
export ProgramFiles
fake_chrome "${CHROMEAGENT_ROOT}C:/Program Files/O'Brien/Google/Chrome/Application/chrome.exe" "x"
# Answers only when the path arrives intact through the environment.
stub_cmd powershell.exe '[ -f "$CHROMEAGENT_EXE" ] && printf "145.0.7300.20\r\n"'
out=$(run_preflight)
unset ProgramFiles
assert_kv CHROME_VERSION 145.0.7300.20 "$out"
assert_kv CHROME_MAJOR 145 "$out"
