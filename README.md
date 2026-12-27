# chromeagent-skill

A portable skill that lets any coding agent drive **your own running Chrome**, with the profile,
cookies, logins, and tabs you already have open, through the
[`chrome-devtools-mcp`](https://www.npmjs.com/package/chrome-devtools-mcp) server.

## Requirements

- **Node.js LTS** with `npx` (hard requirement of `chrome-devtools-mcp`, which needs Node 20.19+,
  22.12+, or 23+). `bunx`, `pnpm dlx`, or a globally installed `chrome-devtools-mcp` can stand in for
  `npx`, not for Node.
- **Google Chrome 144 or newer.** `--autoConnect` attaches to your default profile, and that is a
  144+ feature.
- A **one-time opt-in inside Chrome**: open `chrome://inspect/#remote-debugging` and allow remote
  debugging. Nothing here automates that step. Chrome then also asks you to click **Allow** each time
  the server connects.
- On native Windows, PowerShell 7 (`pwsh`) or the built-in Windows PowerShell 5.1. Both scripts run
  under either; with 5.1, use `powershell -NoProfile -ExecutionPolicy Bypass -File <script>`, since
  its default `Restricted` execution policy refuses to run scripts. WSL cannot reach Chrome on Windows:
  run the agent natively there.

## Install

```bash
git clone https://github.com/rivaldofwijaya/chromeagent-skill.git
```

As a Claude Code plugin:

```bash
claude plugin marketplace add rivaldofwijaya/chromeagent-skill
claude plugin install chromeagent@chromeagent-skill
```

The plugin provides the `chrome-devtools` server itself, so Claude Code needs no setup step and nothing
is written into your project. Restart Claude Code (or run `/reload-plugins`) to start it, then do the
one-time Chrome opt-in above. Its tools are named `mcp__plugin_chromeagent_chrome-devtools__*`. If an
earlier setup left a `chrome-devtools` entry in a project's `.mcp.json`, delete that entry: its
arguments differ from the plugin's, so Claude Code would start both servers. The plugin attaches to stable
Chrome; for Beta, Dev, or Canary, copy the skill instead and run setup with `--channel`.

The setup scripts below are for every other agent, and for Claude Code when you copy the skill instead
of installing the plugin.

Or copy **`skills/chromeagent/`** into your agent's skills location. (Earlier versions of this
README named the copy `chromeagent-skill`; delete that folder when you update.)
That folder is the installable skill, and everything else in this repository is development scaffolding:

```bash
cp -R chromeagent-skill/skills/chromeagent ~/.claude/skills/chromeagent
```

Then replace the placeholder paths below and run setup from your project root:

```bash
cd /path/to/your/project
sh /path/to/chromeagent/scripts/setup-mcp.sh --agent auto
```

On native Windows, use the PowerShell setup script:

```powershell
Set-Location /path/to/your/project
pwsh -File /path/to/chromeagent/scripts/setup-mcp.ps1 -Agent auto
```

Restart your agent afterwards. MCP config is read at startup.

Both setup scripts resolve paths relative to the current working directory, so run them from the project root; the skill's own directory is never the right place. Invoke the scripts by their absolute path from the project-root shell. If the working directory cannot be the project root, pass `--out-dir "<dir>"` (or `-OutDir "<dir>"`) as the explicit output override. Preflight scans config paths relative to its own current working directory and has no `--out-dir`/`-OutDir` override. If setup writes elsewhere, run preflight from that output directory; otherwise it reports `NOT_CONFIGURED` even though the config exists.

For `auto`, markers in the resolved output directory select the target: `.mcp.json` or `.claude/` selects Claude Code, and `opencode.json` or `opencode.jsonc` selects OpenCode. With no marker, `auto` falls back to Claude Code, so in a fresh OpenCode project pass `--agent opencode`.

A successful setup prints the absolute path it wrote; check that path against the project root. `--out-dir` and `-OutDir` require an existing directory; neither script creates it.

The help output is:

`usage: setup-mcp.sh --agent auto|claude|opencode [--runner "<argv>"] [--channel beta|dev|canary] [--out-dir <dir>] [--no-redact] [--force]`

`usage: setup-mcp.ps1 -Agent auto|claude|opencode [-Runner "<argv>"] [-Channel beta|dev|canary] [-OutDir <dir>] [-NoRedact] [-Force]`

### Per agent

| Agent | Config written | Scope |
|---|---|---|
| Claude Code | `./.mcp.json` | project |
| OpenCode | `./opencode.json` (`mcp` key, `type: "local"`) | project |
| Cursor | `./.cursor/mcp.json`, same shape as `.mcp.json`; write it yourself or copy the snippet | project |
| VS Code | `./.vscode/mcp.json`, top-level `servers` shape; write it yourself or copy the VS Code snippet | project |

Preflight detects all four locations, so a hand-written Cursor or VS Code config counts as configured;
under Claude Code it counts only `.mcp.json`, the one Claude Code reads. An existing `opencode.jsonc` is
detected too, but setup leaves it alone and prints the entry for you to merge.
It also reads a server registered with `claude mcp add`, at user scope or at local scope for the
current project, from `~/.claude.json`; that check needs Node.

### Claude Code / Cursor config (`.mcp.json` / `.cursor/mcp.json`)

```json
{
  "mcpServers": {
    "chrome-devtools": {
      "command": "npx",
      "args": ["-y", "chrome-devtools-mcp@1.12.0", "--autoConnect", "--redactNetworkHeaders", "--no-performance-crux", "--no-file-navigations", "--no-usage-statistics"]
    }
  }
}
```

### OpenCode config (`opencode.json`)

OpenCode uses a different shape: its `command` is an array containing the runner and all MCP
arguments.

```json
{
  "$schema": "https://opencode.ai/config.json",
  "mcp": {
    "chrome-devtools": {
      "type": "local",
      "enabled": true,
      "command": ["npx", "-y", "chrome-devtools-mcp@1.12.0", "--autoConnect", "--redactNetworkHeaders", "--no-performance-crux", "--no-file-navigations", "--no-usage-statistics"]
    }
  }
}
```

### VS Code config (`.vscode/mcp.json`)

VS Code uses a top-level `servers` object, not `mcpServers`. Its other top-level sections are
optional `inputs` and optional `sandbox` (macOS/Linux only); `type: "stdio"` is optional because
stdio is the default.

```json
{
  "servers": {
    "chrome-devtools": {
      "command": "npx",
      "args": ["-y", "chrome-devtools-mcp@1.12.0", "--autoConnect", "--redactNetworkHeaders", "--no-performance-crux", "--no-file-navigations", "--no-usage-statistics"]
    }
  }
}
```

Flags: `--runner "<argv>"`, `--channel beta|dev|canary`, `--out-dir "<dir>"`, `--no-redact` to use
something other than `npx`, select a non-stable Chrome, choose an explicit output directory, or stop
redacting network headers (only when you are deliberately
debugging auth headers). `--force` replaces an existing `chrome-devtools` entry that lacks
`--autoConnect` (a `--browserUrl` or `--isolated` fallback); without it setup leaves that entry alone
and exits 3.
PowerShell: `-Runner "<argv>"`, `-Channel beta|dev|canary`, `-OutDir "<dir>"`, `-NoRedact`, and
`-Force` with `setup-mcp.ps1`.

Without `npx`, setup falls back to `bunx`, `pnpm dlx`, then a globally installed
`chrome-devtools-mcp`. The global binary is written without the package spec, so it runs whatever
version you installed, not the pin.

## Check your setup

```bash
cd /path/to/your/project
sh /path/to/chromeagent/scripts/preflight.sh      # macOS, Linux, Git Bash
pwsh -File /path/to/chromeagent/scripts/preflight.ps1
```

It prints `KEY=value` lines ending in one `STATUS=`. `STATUS=READY` validates local conditions only:
the runner, Chrome, config, and browser/debug state. It does not test whether this agent session has
loaded the MCP tools. If the tools are absent, typically because setup just wrote the config, restart
the agent, and in Claude Code approve the `chrome-devtools` server when it asks.
Preflight exits 0 when it produces a verdict; use `STATUS`, not the process exit code.
See `references/troubleshooting.md` for anything else.

## Security note

Attaching to your real profile exposes every logged-in session to the agent and to page content.
Every config, the plugin's included, pins `chrome-devtools-mcp@1.12.0` rather than `@latest`, so
`npx` runs a release that was reviewed here instead of whatever was published last.
`--redactNetworkHeaders` is on by default, and so is `--no-performance-crux`, which stops performance
traces from sending the traced URLs to Google's CrUX API. `--no-file-navigations` is also on by default:
the agent cannot open `file:` URLs, so a page cannot talk it into reading local files through the browser.
`--no-usage-statistics` stops the server sending Google usage data about the agent's tool calls.
The skill's policy requires explicit approval before
reading credentials, cookies, tokens, payment details, or private messages, and confirmation before
destructive, irreversible, or outward-facing actions.

## Repository layout

```
skills/chromeagent/  the skill itself — SKILL.md, references/, and the scripts users run
.claude-plugin/      plugin and marketplace manifests
dev/tests/           the hermetic suite
dev/docs/specs/      records of implemented work
dev/docs/            other development notes
dev/scripts/         development-only scripts
dev/tools/           development-only tooling
dev/reports/         generated reports
dev/examples/        worked examples
```

Only `skills/chromeagent/` ships, plus the manifests in `.claude-plugin/` for plugin installs. Paths inside `SKILL.md` are written as they resolve **after** install, so
`/path/to/chromeagent/scripts/preflight.sh` refers to `skills/chromeagent/scripts/preflight.sh` in this
repository.

## Tests

```bash
sh dev/tests/run-tests.sh                     # every test file
sh dev/tests/run-tests.sh test_setup_mcp.sh   # just the files named
```

Hermetic: every test runs in a sandbox with its own `HOME`, `PATH`, and fake Chrome installs.
PowerShell tests are skipped when `pwsh` is absent. On Windows, run the suite from Git Bash; it is
much slower there because process startup is expensive. The symlink tests are skipped unless Windows
lets you create symlinks (an elevated shell, or Developer Mode on).

## License

[MIT](LICENSE).
