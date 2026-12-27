# preflight.ps1 — chromeagent-skill status probe (Windows PowerShell / pwsh).
# Emits the same KEY=value contract as preflight.sh and always exits 0.
$ErrorActionPreference = 'SilentlyContinue'
$CHROME_MIN_MAJOR = 144
$Root = $env:CHROMEAGENT_ROOT
# The home directory the agents themselves use. Claude Code and OpenCode
# resolve it from USERPROFILE on Windows and HOME elsewhere;
# PowerShell's own $HOME ignores both variables on Windows.
$OnWindows = ($PSVersionTable.PSVersion.Major -lt 6) -or $IsWindows
$UserHome = if ($OnWindows -and $env:USERPROFILE) { $env:USERPROFILE }
            elseif (-not $OnWindows -and $env:HOME) { $env:HOME }
            else { $HOME }

function Test-Cmd([string]$name) { [bool](Get-Command $name -ErrorAction SilentlyContinue) }

function Get-Runner {
  if (Test-Cmd 'npx')  { return @('npx', 'npx -y') }
  if (Test-Cmd 'bunx') { return @('bunx', 'bunx') }
  if (Test-Cmd 'pnpm') { return @('pnpm-dlx', 'pnpm dlx') }
  if (Test-Cmd 'chrome-devtools-mcp') { return @('global', 'chrome-devtools-mcp') }
  return @('none', '')
}

function Get-ChromeCandidates {
  $lad  = $env:LOCALAPPDATA
  $bases = @($env:ProgramFiles, ${env:ProgramFiles(x86)}, $lad) | Where-Object { $_ }
  foreach ($c in @(
    @('stable', 'Chrome'),
    @('beta',   'Chrome Beta'),
    @('dev',    'Chrome Dev'),
    @('canary', 'Chrome SxS'))) {
    foreach ($b in $bases) {
      $exe = Join-Path $b "Google\$($c[1])\Application\chrome.exe"
      if ($Root) { $exe = Join-Path $Root ($exe -replace '^[A-Za-z]:[\\/]', '') }
      [pscustomobject]@{
        Channel = $c[0]
        Path    = $exe
        UserDataDir = Join-Path $lad "Google\$($c[1])\User Data"
      }
    }
  }
  # Last resort: the registry App Paths entry. Under a test root it names the
  # host's real Chrome, which the root exists to hide, so it is skipped there.
  if ($Root) { return }
  $reg = 'HKLM:\SOFTWARE\Microsoft\Windows\CurrentVersion\App Paths\chrome.exe'
  $p = (Get-ItemProperty $reg -ErrorAction SilentlyContinue).'(default)'
  if ($p) {
    [pscustomobject]@{ Channel = 'stable'; Path = $p; UserDataDir = Join-Path $lad 'Google\Chrome\User Data' }
  }
}

# Returns the install on $channel, the one the server attaches to; with it
# absent, the most-preferred install.
function Get-ChromeInfo([string]$channel) {
  if ($env:CHROMEAGENT_FAKE_CHROME) {
    $p = $env:CHROMEAGENT_FAKE_CHROME -split '\|'
    return [pscustomobject]@{ Channel=$p[0]; Path=$p[1]; Version=$p[2]; UserDataDir=$p[3] }
  }
  $installed = @(Get-ChromeCandidates | Where-Object { Test-Path -LiteralPath $_.Path })
  $c = $installed | Where-Object { $_.Channel -eq $channel } | Select-Object -First 1
  if (-not $c) { $c = $installed | Select-Object -First 1 }
  if (-not $c) { return $null }
  $v = (Get-Item -LiteralPath $c.Path).VersionInfo.ProductVersion
  if (-not $v) { $v = 'unknown' }
  return [pscustomobject]@{ Channel=$c.Channel; Path=$c.Path; Version=$v; UserDataDir=$c.UserDataDir }
}

function Get-Major([string]$v) {
  if ($v -match '^(\d+)\.') { return [int]$Matches[1] }
  return 0
}

function Get-DebugPort([string]$udd) {
  $script:PortFileFound = $false
  if ($udd) {
    $f = Join-Path $udd 'DevToolsActivePort'
    if (Test-Path -LiteralPath $f) {
      $line = (Get-Content -LiteralPath $f -TotalCount 1).Trim()
      if ($line -match '^\d+$') { $script:PortFileFound = $true; return $line }
    }
  }
  return '9222'
}

function Get-DebugReachable([string]$port) {
  # Mirrors debug_reachable in preflight.sh: a non-200 response still means
  # something answered — that is the chrome://inspect opt-in endpoint, which is
  # WebSocket-only and serves 404 for every HTTP path.
  $uri = "http://127.0.0.1:$port/json/version"
  $params = @{ Uri = $uri; TimeoutSec = 2; UseBasicParsing = $true; ErrorAction = 'Stop' }
  $cmd = Get-Command Invoke-WebRequest
  if ($cmd.Parameters.ContainsKey('SkipHttpErrorCheck')) { $params['SkipHttpErrorCheck'] = $true }
  # PowerShell 7 honours http_proxy for a loopback URL, so -NoProxy forces the
  # direct connection preflight.sh gets by clearing the proxy environment.
  # Windows PowerShell 5.1 has no such parameter: Invoke-WebRequest inherits
  # WebRequest.DefaultWebProxy, i.e. whatever the system proxy is. Loopback is
  # normally exempt, but that is a property of the configured proxy rather than
  # a guarantee, so null the default for the duration of the probe instead.
  $hasNoProxy = $cmd.Parameters.ContainsKey('NoProxy')
  $savedProxy = $null
  if ($hasNoProxy) {
    $params['NoProxy'] = $true
  } else {
    $savedProxy = [System.Net.WebRequest]::DefaultWebProxy
    [System.Net.WebRequest]::DefaultWebProxy = $null
  }
  try {
    $r = Invoke-WebRequest @params
    if (-not $r) { return 'no' }
    if ($r.StatusCode -eq 200) { return 'yes' }
    return 'optin'
  } catch {
    # A response object means a status arrived (Windows PowerShell 5.1 path);
    # its absence means a transport failure.
    if ($_.Exception.Response) { return 'optin' }
    return 'no'
  } finally {
    if (-not $hasNoProxy) { [System.Net.WebRequest]::DefaultWebProxy = $savedProxy }
  }
}

# Mirrors running_as_plugin in preflight.sh: true when the plugin root these
# scripts belong to sits inside Claude Code's plugins directory, where a
# plugin install puts it (<config>/plugins/cache/<marketplace>/<plugin>/<version>/).
function Test-RunningAsPlugin {
  $root = Resolve-Path -LiteralPath (Join-Path $PSScriptRoot '../../..') -ErrorAction SilentlyContinue
  $configDir = if ($env:CLAUDE_CONFIG_DIR) { $env:CLAUDE_CONFIG_DIR } else { Join-Path $UserHome '.claude' }
  $plugins = Resolve-Path -LiteralPath (Join-Path $configDir 'plugins') -ErrorAction SilentlyContinue
  if (-not $root -or -not $plugins) { return $false }
  $r = $root.ProviderPath.TrimEnd('\', '/') + [IO.Path]::DirectorySeparatorChar
  $p = $plugins.ProviderPath.TrimEnd('\', '/') + [IO.Path]::DirectorySeparatorChar
  # Windows paths are case-insensitive.
  $cmp = if ($OnWindows) { [StringComparison]::OrdinalIgnoreCase } else { [StringComparison]::Ordinal }
  return $r.StartsWith($p, $cmp)
}

# Mirrors config_has_server and config_channel in preflight.sh. On a match,
# records the entry's --channel (stable when it has none).
function Test-ServerText([string]$t) {
  if ($t -cnotmatch 'chrome-devtools' -or $t -cnotmatch '--(autoConnect|auto-connect)') { return $false }
  $script:ConfigChannel = 'stable'
  if (($t -replace '\s', '') -cmatch 'chrome-devtools[^\]]*"--channel[=",]*([a-z]+)"') {
    $script:ConfigChannel = $Matches[1]
  }
  return $true
}

function Get-ConfigFile {
  # Mirrors scan_config in preflight.sh: under Claude Code, a plugin install's
  # own manifest provides the server and no config file is written. A clone
  # has the same manifest beside its scripts, but nothing loads it there.
  if (($env:CLAUDECODE -eq '1') -and (Test-RunningAsPlugin)) {
    $manifest = Join-Path $PSScriptRoot '../../../.claude-plugin/plugin.json'
    if (Test-Path -LiteralPath $manifest) {
      if (Test-ServerText (Get-Content -LiteralPath $manifest -Raw)) {
        return (Resolve-Path -LiteralPath $manifest).ProviderPath
      }
    }
  }
  $paths = @('./.mcp.json')
  # Claude Code reads none of these, so under it they prove nothing.
  if ($env:CLAUDECODE -ne '1') {
    $paths += @(
      './.vscode/mcp.json', './.cursor/mcp.json', './opencode.json', './opencode.jsonc',
      (Join-Path $UserHome '.config/opencode/opencode.json'),
      (Join-Path $UserHome '.config/opencode/opencode.jsonc')
    )
  }
  foreach ($p in $paths) {
    if ((Test-Path -LiteralPath $p) -and (Test-ServerText (Get-Content -LiteralPath $p -Raw))) { return $p }
  }
  $claudeDir = if ($env:CLAUDE_CONFIG_DIR) { $env:CLAUDE_CONFIG_DIR } else { $UserHome }
  $claudeJson = Join-Path $claudeDir '.claude.json'
  if ((Test-Path -LiteralPath $claudeJson) -and (Test-ClaudeConfig $claudeJson)) { return $claudeJson }
  return $null
}

function Test-ServerMap($servers) {
  if (-not $servers) { return $false }
  foreach ($s in $servers.PSObject.Properties) {
    if (Test-ServerText ($s.Name + ($s.Value | ConvertTo-Json -Depth 10 -Compress))) { return $true }
  }
  return $false
}

# Mirrors claude_config_channel in preflight.sh: user scope is the top-level
# mcpServers, local scope is projects[<cwd>].mcpServers. The file holds every
# project's local scope, so it is parsed rather than matched as text.
function Test-ClaudeConfig([string]$path) {
  try {
    $doc = Get-Content -LiteralPath $path -Raw -ErrorAction Stop | ConvertFrom-Json -ErrorAction Stop
  } catch { return $false }
  if (-not $doc) { return $false }
  if (Test-ServerMap $doc.mcpServers) { return $true }
  if (-not $doc.projects) { return $false }
  $here = ((Get-Location).ProviderPath -replace '\\', '/').TrimEnd('/')
  foreach ($p in $doc.projects.PSObject.Properties) {
    $key = ($p.Name -replace '\\', '/').TrimEnd('/')
    if ($key -eq $here -and (Test-ServerMap $p.Value.mcpServers)) { return $true }
  }
  return $false
}

$runner = Get-Runner
$chrome = $null
$version = 'unknown'
$major = 0
$udd = ''
# Mirrors preflight.sh: Chrome discovery is unconditional. A missing runner is
# not evidence about Chrome, and $status still tests $runner[0] first, so this
# changes diagnostic fields only.
$script:ConfigChannel = 'stable'
$cfg = Get-ConfigFile
$chrome = Get-ChromeInfo $script:ConfigChannel
if ($chrome) {
  $version = $chrome.Version
  $major = Get-Major $version
  $udd = $chrome.UserDataDir
}
$running = if (Get-Process -Name 'chrome' -ErrorAction SilentlyContinue) { 'yes' } else { 'no' }
$port    = Get-DebugPort $udd
$reach   = if ($running -eq 'yes') { Get-DebugReachable $port } else { 'no' }
# An entry for a channel that is not installed does not count as configured.
$configured = [bool]$cfg -and (-not $chrome -or $chrome.Channel -eq $script:ConfigChannel)

"PLATFORM=windows"
"RUNNER=$($runner[0])"
"RUNNER_CMD=$($runner[1])"
"CHROME_PATH=$(if ($chrome) { $chrome.Path } else { 'none' })"
"CHROME_CHANNEL=$(if ($chrome) { $chrome.Channel } else { 'none' })"
"CHROME_VERSION=$version"
"CHROME_MAJOR=$major"
"CHROME_OK=$(if ($major -ge $CHROME_MIN_MAJOR) { 'yes' } else { 'no' })"
"USER_DATA_DIR=$udd"
"CHROME_RUNNING=$running"
"DEBUG_PORT=$port"
"DEBUG_REACHABLE=$reach"
"MCP_CONFIG_FILE=$(if ($cfg) { $cfg } else { 'none' })"
"MCP_CONFIGURED=$(if ($configured) { 'yes' } else { 'no' })"

$status =
  if ($runner[0] -eq 'none') { 'NODE_MISSING' }
  elseif (-not $chrome) { 'CHROME_MISSING' }
  elseif ($major -lt $CHROME_MIN_MAJOR) { 'CHROME_TOO_OLD' }
  elseif (-not $configured) { 'NOT_CONFIGURED' }
  elseif ($running -eq 'no') { 'CHROME_NOT_RUNNING' }
  # --autoConnect finds Chrome through DevToolsActivePort and nothing else.
  elseif ($reach -ne 'no' -and $script:PortFileFound) { 'READY' }
  else { 'NEEDS_OPT_IN' }
"STATUS=$status"
exit 0
