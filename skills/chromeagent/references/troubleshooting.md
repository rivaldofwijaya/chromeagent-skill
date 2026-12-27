# Troubleshooting

Run `sh /path/to/chromeagent/scripts/preflight.sh` (or `pwsh -File /path/to/chromeagent/scripts/preflight.ps1`) from the project root and match the `STATUS=` line.
Preflight emits a verdict and exits 0; use `STATUS`, not the process exit code.

## `NODE_MISSING`

No `npx`, `bunx`, `pnpm`, or global `chrome-devtools-mcp`.

- macOS: `brew install node`
- Windows: `winget install OpenJS.NodeJS.LTS` (or `choco install nodejs-lts`)
- Linux: your distro package, or `nvm install --lts`

Then re-run preflight. The server is a Node program, so the other runners do not replace Node. Setup
picks up `bunx`, `pnpm`, or a globally installed `chrome-devtools-mcp` on its own when `npx` is absent;
`--runner` is only for overriding that choice.

## `CHROME_MISSING`

No Chrome or Chromium was found in the standard locations for your platform. Install Google Chrome,
or if it lives somewhere unusual, use the `--browserUrl` fallback below.

WSL is probed as Linux, so Chrome installed on Windows is not found from there. Run the agent natively
on Windows, with the `.ps1` scripts, to drive it.

## `CHROME_TOO_OLD`

`--autoConnect` needs Chrome 144+. Preflight reports the version it found in `CHROME_VERSION`.
Update Chrome (Menu → Help → About Google Chrome), or use a fallback:

- **`--browserUrl`**: launch Chrome yourself with `--remote-debugging-port=9222` **and a separate
  `--user-data-dir`**, then configure `--browserUrl=http://127.0.0.1:9222`. No 144 opt-in needed, but
  it is not your normal profile unless you point it at one. Chrome refuses `--remote-debugging-port`
  against the default profile, which is why the separate dir is mandatory.
  This is the launch mode that yields `DEBUG_REACHABLE=yes` and serves `/json/list`; the
  `chrome://inspect` opt-in yields `DEBUG_REACHABLE=optin` and serves neither.
- **`--isolated`**: the MCP server launches a throwaway profile. **You lose all cookies and logins.**

## `NOT_CONFIGURED`

No `chrome-devtools` entry with `--autoConnect` in any scanned config. Run `sh /path/to/chromeagent/scripts/setup-mcp.sh --agent auto`, then **restart your agent**. MCP config is read at startup.
On native Windows, use `pwsh -File /path/to/chromeagent/scripts/setup-mcp.ps1 -Agent auto` instead. Pass any reported beta/dev/canary channel as described in `references/setup.md`.

Under Claude Code (`CLAUDECODE=1`), a plugin install counts first: the plugin's own
`.claude-plugin/plugin.json` provides the server, so no config file exists to find. It counts only
when the scripts run from Claude Code's plugins directory (`~/.claude/plugins/`, or
`$CLAUDE_CONFIG_DIR/plugins/`); the same manifest in a git clone is not loaded by anything, so it
does not count. Then scanned, in
order: `./.mcp.json`, `./.vscode/mcp.json`, `./.cursor/mcp.json`, `./opencode.json`,
`./opencode.jsonc`, `~/.config/opencode/opencode.json`, `~/.config/opencode/opencode.jsonc` (under
Claude Code only `./.mcp.json` of these, the one it reads), then Claude Code's
`~/.claude.json` (or `$CLAUDE_CONFIG_DIR/.claude.json`): its user-scope servers, and its local-scope
servers for the current directory only, as `claude mcp add -s user` and `claude mcp add` write them.
That last file is parsed with Node, so without Node a server registered only there is not seen.

`NOT_CONFIGURED` with a path in `MCP_CONFIG_FILE` means the entry there names a Chrome channel that is
not installed. See the channel notes in `references/setup.md`.

## Config was written to the wrong directory

**Symptom:** Setup reports success but preflight still says `NOT_CONFIGURED`, or the agent never gains the tools.

**Cause:** Both setup scripts resolve paths against the working directory, and a shell that was `cd`'d elsewhere — for example into the skill's own directory — silently retargets the write. Preflight also scans config paths relative to its own working directory, so it will not find a config written by `--out-dir`/`-OutDir` when run from a different directory.

**Fix:** Check the absolute path in setup's output, move or delete the stray file, then re-run setup from the project root or pass `--out-dir` (or `-OutDir`). If you use an output-directory override, run preflight from that same directory.

## Existing config could not be merged

Symptom: setup reports that an existing file is invalid, cannot be written, or is already present
without Node, and exits 3. The existing config is left untouched.

Cause: POSIX `setup-mcp.sh` uses Node to parse and merge an existing JSON config. It reports
`already exists and Node is unavailable, so it was left untouched` and prints a snippet for manual
merge when Node is unavailable. Invalid JSON and other existing-file setup failures also exit 3.
`setup-mcp.ps1` always merges an existing config natively because PowerShell has a JSON parser; the `sh` manual-merge branch is unreachable on Windows. This asymmetry is deliberate. Invalid JSON and
other existing-file setup failures on Windows also exit 3.

A different exit 3: `already has a chrome-devtools entry without --autoConnect; not replacing it`.
The existing entry is a fallback (`--browserUrl` or `--isolated`) and setup will not overwrite it
unasked. Keep it and start the browser it points at, or re-run setup with `--force` (`-Force`) to go
back to `--autoConnect`.

Fix: preserve a copy of the existing file, repair its JSON or permissions, then rerun setup. On
POSIX without Node, merge the printed `chrome-devtools` entry by hand, or install Node and rerun.
On Windows, rerun `pwsh -File /path/to/chromeagent/scripts/setup-mcp.ps1 -Agent auto` after repairing the file. Exit 3 is a setup failure on either platform; it is not only the manual-merge case. Restart the agent after
a successful setup.

## `CHROME_NOT_RUNNING`

Open Chrome normally (no special flags) and re-run preflight.

## `NEEDS_OPT_IN`

Chrome is running but is not exposing a debugging endpoint. Open
`chrome://inspect/#remote-debugging` and allow remote debugging there. It is a one-time per-profile choice, and
you can revoke it from the same page. Nothing automates this; it is a deliberate human gate. It is
separate from the **Allow** dialog Chrome shows each time the server connects.

If you already allowed it: fully quit Chrome (not just the window) and reopen it, then re-run
preflight.

The opt-in endpoint is **WebSocket-only**. It exposes exactly the browser endpoint named on line 2
of `DevToolsActivePort` and answers `404` to every HTTP path, including `/json/version` and the rest
of the `/json/*` family. A manual `curl http://127.0.0.1:<DEBUG_PORT>/json/version` returning `404` is
therefore **not** evidence of a broken setup — it is what a healthy opt-in looks like.

Use the values preflight already printed — `DEBUG_PORT` and `USER_DATA_DIR` — rather than the
defaults. A beta, dev, or canary profile has its own directory, and Chrome can pick a port other
than 9222. The checks that do work:

- `lsof -nP -iTCP:<DEBUG_PORT> -sTCP:LISTEN` — something is listening on the port. On Windows:
  `Get-NetTCPConnection -LocalPort <DEBUG_PORT> -State Listen | ForEach-Object { Get-Process -Id $_.OwningProcess }`,
  which also names the listening process.
- `cat "<USER_DATA_DIR>/DevToolsActivePort"` — line 1 is the port, line 2 is the
  `/devtools/browser/<uuid>` path. On Windows: `Get-Content "<USER_DATA_DIR>\DevToolsActivePort"`.

Preflight reports this state as `DEBUG_REACHABLE=optin`.

## `READY` but `list_pages` fails

Chrome asks the user to allow every new debugging session, on top of the `chrome://inspect` opt-in, and
preflight cannot see that dialog. Look for it in Chrome (it can sit behind another window), click
**Allow**, and call `list_pages` again. If no dialog appears, the endpoint may not be Chrome's: see the
stale-file case under "Other `READY` checks", or quit and reopen Chrome.

## `READY` but the MCP tools are absent from the session

**Symptom:** Preflight reports `STATUS=READY`, but this agent session has no `chrome-devtools` tools.

**Cause:** `READY` validates local conditions only: runner, Chrome, config, and browser/debug state.
Preflight cannot see whether the agent's MCP client has loaded its tools. This is common immediately
after setup writes the config.

**Fix:** Restart the agent in this project. The MCP server loads at agent startup.

If the tools still do not appear:

- **Another agent's config.** Outside Claude Code, preflight accepts any agent's file. If
  `MCP_CONFIG_FILE` is not one your agent reads, run setup with your own `--agent`.
- **Not approved.** Claude Code asks before it uses a server from a project's `.mcp.json`. Check with
  `claude mcp get chrome-devtools`; if it is pending or rejected, run `claude mcp reset-project-choices`,
  restart, and approve it.
- **Node too old.** `chrome-devtools-mcp` needs Node 20.19+, 22.12+, or 23+, and exits with
  `does not support Node <version>` otherwise. Preflight only checks that a runner exists. Run
  `node --version`; upgrade to the current LTS if it is older.
- **Anything else.** Run `npx chrome-devtools-mcp@1.12.0 --help` from the same shell to see whether
  the server starts at all.

### Other `READY` checks

- `DEBUG_REACHABLE=optin` means something answered on the debug port with a non-200 status. That is
  the normal value for a `chrome://inspect` opt-in, whose endpoint is WebSocket-only. It reports
  `READY` only when Chrome's `DevToolsActivePort` file is also present, so the two together are the
  evidence; the real connection remains the final test. `DEBUG_REACHABLE=yes` means the classic
  `--remote-debugging-port` launch, which does serve `/json/version` over plain HTTP. Without the port
  file that is some other program or a separate debugging Chrome, which `--autoConnect` never attaches
  to, so the verdict stays `NEEDS_OPT_IN`.
- An uncommon false `READY` can occur if `DevToolsActivePort` is stale. Chrome does not delete the
  file when opt-in is revoked, and preflight trusts line 1 both as the port to probe and as the port-file
  corroboration. If an unrelated listener occupies that port and returns any response, preflight
  sees that plus the port file and reports `STATUS=READY`, even though Chrome is not
  serving DevTools there. `READY` validates local conditions only; the real connection remains the final
  test. To tell, run `lsof -nP -iTCP:<DEBUG_PORT> -sTCP:LISTEN` (on Windows, the
  `Get-NetTCPConnection` command in the `NEEDS_OPT_IN` section) and confirm the listener is a Google
  Chrome process, then check that line 1 of `<USER_DATA_DIR>/DevToolsActivePort` is the port you
  expect — taking both values from preflight's own output rather than assuming port 9222 and the
  stable-channel profile. Delete the stale file and/or free the port, re-do the opt-in, and re-run
  preflight; Chrome rewrites the file when opt-in is granted.
  A stale file with nothing listening yields `DEBUG_REACHABLE=no` and correctly leads to
  `NEEDS_OPT_IN`, so this is a rare squatter edge case, not a routine failure.
- Preflight reports `DEBUG_REACHABLE=unknown` on machines with no `curl`, `wget`, or `node` to probe
  with. If a port file existed it still reports `READY` and lets the real connection be the test,
  so a failure here means the endpoint genuinely is not answering. Re-do the opt-in.
- Non-stable Chrome keeps its profile elsewhere. Check `CHROME_CHANNEL`; if it is not the Chrome you
  use, re-run setup with `--channel beta|dev|canary`, or without `--channel` for stable.
- If `CHROME_CHANNEL=chromium`, do not pass `--channel chromium` to `setup-mcp.sh` or `-Channel
  chromium` to `setup-mcp.ps1`; neither setup CLI accepts it. Use the `--browserUrl` fallback or a
  supported Chrome channel instead.
- Multiple Chrome channels running at once: `--autoConnect` picks the channel's default profile, so
  quit the ones you are not targeting.

## Network headers look redacted

That is `--redactNetworkHeaders`, on by default. Re-run setup with `--no-redact` only when you are
deliberately debugging auth headers, and be aware the agent will then see them.

## A `file:` URL is rejected

That is `--no-file-navigations`, on by default, so the agent cannot open local files in the browser. To
allow it, remove the flag from the `chrome-devtools` entry by hand and restart the agent. The flag
needs `chrome-devtools-mcp` 1.11 or newer; setup pins 1.12.0, and a hand-written config pinned to an
older version may fail to start with it.

## Performance traces show no field data

That is `--no-performance-crux`, on by default, so traces do not send the traced URLs to Google's CrUX
API. To get field data, remove the flag from the `chrome-devtools` entry by hand and restart the
agent; the traced URLs will then leave the machine.
