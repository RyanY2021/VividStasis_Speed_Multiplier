# Installs the mods of this release into vivid/stasis on Windows.
# Start it with install-windows.bat (double-click it, or drag the game folder
# onto it), and remove the mods with uninstall-windows.bat. Or, in PowerShell:
#   powershell -ExecutionPolicy Bypass -File install-windows.ps1 [-Uninstall] [-Force] ["game folder"]
#
# Without a folder, the game is looked for in the Steam libraries. The game's
# own data.win is kept as data.win.original, the mods in the mods folder are
# applied to it, and the result becomes the new data.win. Saves are not touched.
#
# Mods from another download (for example Break Skip) that are in the game now
# are not in the new data.win unless their folder is in the mods folder here:
# the installer says so and asks before it goes on.
#
# The mods are applied with UndertaleModTool's command-line tool, version
# 0.9.2.0. When it is not in the UTMT_CLI folder yet, it is downloaded from its
# GitHub release and its SHA-256 is checked.
#
# -Force applies the mods again when they are already installed.

param(
    [Parameter(Position = 0)][string]$GamePath = '',
    [switch]$Uninstall,
    [switch]$Force
)

$ErrorActionPreference = 'Stop'
$Here = $PSScriptRoot
$Release = (Get-Content -LiteralPath (Join-Path $Here 'VERSION') -TotalCount 1).Trim()
# What the installer's notes in the game folder call this release. (Not the bare
# version: another mod's installer must never take it for its own release.)
$ReleaseId = 'VividStasis_Speed_Multiplier ' + $Release
$ModsDir = Join-Path $Here 'mods'
$Loader = Join-Path $Here 'tools\mods\apply_mods.csx'
$CliDir = Join-Path $Here 'UTMT_CLI'
$LogPath = Join-Path $Here 'install.log'
$UtmtVersion = '0.9.2.0'
$UtmtAsset = 'UTMT_CLI_v' + $UtmtVersion + '-Windows.zip'
$UtmtSha256 = 'e7573e45d107be34f81f955c6e4afc3c7c8f2628e5a6f307a871e3825b3dfb40'
$UtmtUrl = 'https://github.com/UnderminersTeam/UndertaleModTool/releases/download/' + $UtmtVersion + '/' + $UtmtAsset

# The game's own data.win (SHA-256) for the versions these mods were made for.
$KnownGames = @{
    '73e98f6c77f66675af9ce5cc52e4710457e4eefc82e91ef245b7d9ba12c15e45' = '6.2.2.2 (Steam)'
    '84129efbcf0085fb11bd505fc4bde8c3b91fee3832e13abef728f9e9eaa5ef2c' = '1.0.0 (offline release)'
}

function Say([string]$Text) { Write-Host $Text }

function Fail([string]$Text) { throw $Text }

# The answer typed (y or n), or the default when Enter is pressed.
function Ask([string]$Question, [bool]$Default) {
    $answer = Read-Host $Question
    if ([string]::IsNullOrWhiteSpace($answer)) { return $Default }
    return $answer.Trim().ToLowerInvariant().StartsWith('y')
}

function Get-Sha256([string]$Path) {
    return (Get-FileHash -Algorithm SHA256 -LiteralPath $Path).Hash.ToLowerInvariant()
}

function Test-GameRunning {
    return [bool](Get-Process -Name 'VIVIDSTASIS' -ErrorAction SilentlyContinue)
}

# The installer's notes in the game folder (data.win.mods.txt): key=value lines.
function Read-Marker([string]$Path) {
    $info = @{}
    if (Test-Path -LiteralPath $Path) {
        foreach ($line in Get-Content -LiteralPath $Path) {
            if ($line -match '^([a-z0-9_]+)=(.*)$') { $info[$Matches[1]] = $Matches[2].Trim() }
        }
    }
    return $info
}

# The mods in the mods folder that the loader applies (their mod.json says
# "enabled": true), each as "id version", the way the loader and the notes in
# the game folder name them.
function Get-ReleaseMods {
    $list = @()
    foreach ($dir in Get-ChildItem -LiteralPath $ModsDir -Directory -ErrorAction SilentlyContinue) {
        $json = Join-Path $dir.FullName 'mod.json'
        if (-not (Test-Path -LiteralPath $json)) { continue }
        $text = Get-Content -LiteralPath $json -Raw
        if ($text -notmatch '"enabled"\s*:\s*true') { continue }
        $id = ''
        $version = ''
        if ($text -match '"id"\s*:\s*"([^"]+)"') { $id = $Matches[1] }
        if ($text -match '"version"\s*:\s*"([^"]+)"') { $version = $Matches[1] }
        if ($id) { $list += ($id + ' ' + $version).Trim() }
    }
    return @($list)
}

# The mods the notes in the game folder say are in data.win: "id version" each.
function Get-InstalledMods($Info) {
    if (-not $Info['mods']) { return @() }
    return @($Info['mods'] -split ',' | ForEach-Object { $_.Trim() } | Where-Object { $_ })
}

# Of $Installed, the mods whose id is not one of $Mine.
function Get-OtherMods($Installed, $Mine) {
    $ids = @($Mine | ForEach-Object { ($_ -split ' ')[0] })
    return @($Installed | Where-Object { $ids -notcontains ($_ -split ' ')[0] })
}

# Steam library folders: Steam's own folder and those in its libraryfolders.vdf.
function Get-SteamLibraries {
    $roots = @()
    foreach ($key in @('HKCU:\Software\Valve\Steam', 'HKLM:\SOFTWARE\WOW6432Node\Valve\Steam', 'HKLM:\SOFTWARE\Valve\Steam')) {
        try {
            $item = Get-ItemProperty -LiteralPath $key -ErrorAction Stop
            foreach ($name in @('SteamPath', 'InstallPath')) {
                if ($item.PSObject.Properties[$name] -and $item.$name) { $roots += ($item.$name -replace '/', '\') }
            }
        } catch { }
    }
    $libs = @()
    foreach ($root in $roots) {
        if (-not (Test-Path -LiteralPath (Join-Path $root 'steamapps'))) { continue }
        $libs += $root
        $vdf = Join-Path $root 'steamapps\libraryfolders.vdf'
        if (Test-Path -LiteralPath $vdf) {
            foreach ($line in Get-Content -LiteralPath $vdf) {
                if ($line -match '^\s*"path"\s+"(.+)"\s*$') { $libs += ($Matches[1] -replace '\\\\', '\') }
            }
        }
    }
    return @($libs | ForEach-Object { $_.TrimEnd('\') } | Sort-Object -Unique)
}

# Game folders found in the Steam libraries: a data.win next to VIVIDSTASIS.exe.
function Find-Games {
    $found = @()
    foreach ($lib in Get-SteamLibraries) {
        $common = Join-Path $lib 'steamapps\common'
        if (-not (Test-Path -LiteralPath $common)) { continue }
        foreach ($dir in Get-ChildItem -LiteralPath $common -Directory -ErrorAction SilentlyContinue) {
            if ((Test-Path -LiteralPath (Join-Path $dir.FullName 'data.win')) -and
                (Test-Path -LiteralPath (Join-Path $dir.FullName 'VIVIDSTASIS.exe'))) {
                $found += $dir.FullName
            }
        }
    }
    return @($found | Sort-Object -Unique)
}

# The game folder: from the argument, the Steam libraries or a question.
function Resolve-Game([string]$PathArg) {
    $p = $PathArg.Trim().Trim('"')
    if (-not $p) {
        $games = @(Find-Games)
        if ($games.Count -eq 1) {
            Say ('Found the game: ' + $games[0])
            $p = $games[0]
        } else {
            if ($games.Count -gt 1) {
                Say 'The game is in more than one place:'
                foreach ($g in $games) { Say ('  ' + $g) }
            }
            Say 'Type or paste the game folder (the one with VIVIDSTASIS.exe and data.win; in Steam:'
            Say 'right-click vivid/stasis > Manage > Browse local files, then copy the address),'
            Say 'or drag the folder into this window, then press Enter.'
            $p = (Read-Host 'Game folder').Trim().Trim('"')
        }
    }
    if ($p -and (Test-Path -LiteralPath $p -PathType Leaf) -and ((Split-Path -Leaf $p) -ieq 'data.win')) {
        $p = Split-Path -Parent $p
    }
    if (-not $p -or -not (Test-Path -LiteralPath $p -PathType Container)) { Fail ('Not a folder: ' + $p) }
    $full = (Resolve-Path -LiteralPath $p).ProviderPath
    if (-not (Test-Path -LiteralPath (Join-Path $full 'data.win'))) { Fail ('There is no data.win in ' + $full) }
    return $full
}

# UndertaleModCli.exe in the UTMT_CLI folder, downloaded first when it is not there.
function Get-Cli {
    if (Test-Path -LiteralPath $CliDir) {
        $exe = Get-ChildItem -LiteralPath $CliDir -Recurse -File -Filter 'UndertaleModCli.exe' -ErrorAction SilentlyContinue | Select-Object -First 1
        if ($exe) { return $exe.FullName }
    }
    Say ''
    Say "The mods are applied with UndertaleModTool's command-line tool, version"
    Say ($UtmtVersion + ', which is not in the UTMT_CLI folder yet.')
    if (-not (Ask ('Download it from GitHub (UnderminersTeam/UndertaleModTool, ' + $UtmtAsset + ')? [Y/n]') $true)) {
        Fail ('Put the contents of ' + $UtmtAsset + ' from https://github.com/UnderminersTeam/UndertaleModTool/releases/tag/' + $UtmtVersion + ' into ' + $CliDir)
    }
    New-Item -ItemType Directory -Force -Path $CliDir | Out-Null
    $zip = Join-Path $CliDir $UtmtAsset
    [Net.ServicePointManager]::SecurityProtocol = [Net.ServicePointManager]::SecurityProtocol -bor [Net.SecurityProtocolType]::Tls12
    Say 'Downloading...'
    $oldProgress = $ProgressPreference
    $ProgressPreference = 'SilentlyContinue'
    try {
        Invoke-WebRequest -UseBasicParsing -Uri $UtmtUrl -OutFile $zip
    } catch {
        if (Test-Path -LiteralPath $zip) { Remove-Item -LiteralPath $zip -Force }
        Fail ('The download failed: ' + $_.Exception.Message)
    } finally {
        $ProgressPreference = $oldProgress
    }
    if ((Get-Sha256 $zip) -ne $UtmtSha256) {
        Remove-Item -LiteralPath $zip -Force
        Fail ($UtmtAsset + ' is not the expected file (its SHA-256 differs), so it was deleted. Try again.')
    }
    Expand-Archive -LiteralPath $zip -DestinationPath $CliDir -Force
    Remove-Item -LiteralPath $zip -Force
    $exe = Get-ChildItem -LiteralPath $CliDir -Recurse -File -Filter 'UndertaleModCli.exe' | Select-Object -First 1
    if (-not $exe) { Fail ('UndertaleModCli.exe is not in ' + $UtmtAsset) }
    Say "UndertaleModTool's command-line tool is ready."
    return $exe.FullName
}

# Runs the mod loader; returns the exit code and everything it printed.
function Invoke-Loader([string]$Cli, [string]$Source, [string]$Output) {
    $psi = New-Object System.Diagnostics.ProcessStartInfo
    $psi.FileName = $Cli
    $psi.Arguments = 'load "' + $Source + '" -s "' + $Loader + '" -o "' + $Output + '" -f'
    $psi.UseShellExecute = $false
    $psi.CreateNoWindow = $true
    $psi.RedirectStandardInput = $true
    $psi.RedirectStandardOutput = $true
    $psi.RedirectStandardError = $true
    $psi.EnvironmentVariables['VS_MODS_DIR'] = $ModsDir
    $proc = [System.Diagnostics.Process]::Start($psi)
    $proc.StandardInput.Close()
    $out = $proc.StandardOutput.ReadToEndAsync()
    $err = $proc.StandardError.ReadToEndAsync()
    while (-not $proc.WaitForExit(5000)) { Write-Host -NoNewline '.' }
    $proc.WaitForExit()
    Write-Host ''
    $text = $out.Result + "`r`n" + $err.Result
    Set-Content -LiteralPath $LogPath -Value $text -Encoding UTF8
    return @{ Code = $proc.ExitCode; Log = $text }
}

function Install-Mods {
    $game = Resolve-Game $GamePath
    $data = Join-Path $game 'data.win'
    $orig = Join-Path $game 'data.win.original'
    $new = Join-Path $game 'data.win.new'
    $marker = Join-Path $game 'data.win.mods.txt'
    $mine = @(Get-ReleaseMods)
    if ($mine.Count -eq 0) { Fail ('There is no mod to install in ' + $ModsDir) }
    if (Test-GameRunning) { Fail 'Close the game first.' }
    if (Test-Path -LiteralPath $new) { Remove-Item -LiteralPath $new -Force }
    Say 'Checking the game files (this takes a moment)...'
    $cur = Get-Sha256 $data
    $info = Read-Marker $marker
    if ($info['modded_sha256'] -and ($info['modded_sha256'] -eq $cur)) {
        # data.win is a file an installer made: start again from the original.
        if (-not (Test-Path -LiteralPath $orig)) {
            Fail 'data.win has the mods, but data.win.original is missing. In Steam: right-click vivid/stasis > Properties > Installed Files > Verify integrity of game files, then run this again.'
        }
        $installed = @(Get-InstalledMods $info)
        $missing = @($mine | Where-Object { $installed -notcontains $_ })
        if (($missing.Count -eq 0) -and -not $Force) {
            Say ('Already installed in ' + $game + ': ' + ($mine -join ', ') + '.')
            Say '(install-windows.ps1 -Force applies it again.)'
            return
        }
        $others = @(Get-OtherMods $installed $mine)
        if ($others.Count -gt 0) {
            Say ''
            Say ('Also installed in the game: ' + ($others -join ', ') + '.')
            Say 'This installer only has the mods in its own mods folder, so going on removes'
            Say 'the other one. To keep both, copy the other mod''s folder (mods\<its id> in'
            Say ('its own download) into ' + $ModsDir)
            Say 'and run this again.'
            if (-not (Ask ('Install without ' + ($others -join ', ') + '? [y/N]') $false)) { Fail 'Stopped. Nothing was changed.' }
        }
        $src = $orig
        $srcSha = Get-Sha256 $orig
    } else {
        if ((Test-Path -LiteralPath $orig) -and -not (Test-Path -LiteralPath $marker)) {
            Say 'There is already a data.win.original in this folder that this installer did not make.'
            Say "It will be replaced by the current data.win, which must be the game's own."
            if (-not (Ask 'Continue? [y/N]' $false)) { Fail 'Stopped. Nothing was changed.' }
        }
        $src = $data
        $srcSha = $cur
    }
    if ($KnownGames.ContainsKey($srcSha)) {
        Say ('Game version: ' + $KnownGames[$srcSha])
    } else {
        Say 'This version of the game has not been tested with these mods.'
        Say 'The installer can try: if a mod does not fit, it stops and changes nothing.'
        if (-not (Ask 'Try anyway? [y/N]' $false)) { Fail 'Stopped. Nothing was changed.' }
    }
    $cli = Get-Cli
    Say ('Applying the mods; this can take a minute or two (log: ' + $LogPath + ')')
    $run = Invoke-Loader $cli $src $new
    $modsLines = @($run.Log -split '\r?\n' | Where-Object { $_ -match '^\[mods\]' })
    $last = ''
    if ($modsLines.Count -gt 0) { $last = $modsLines[$modsLines.Count - 1].Trim() }
    $ok = ($run.Code -eq 0) -and ($last -eq '[mods] OK') -and (Test-Path -LiteralPath $new)
    if ($ok) {
        $ratio = (Get-Item -LiteralPath $new).Length / (Get-Item -LiteralPath $src).Length
        $ok = ($ratio -gt 0.95) -and ($ratio -lt 1.05)
    }
    if (-not $ok) {
        if (Test-Path -LiteralPath $new) { Remove-Item -LiteralPath $new -Force }
        $modsLines | Select-Object -Last 3 | ForEach-Object { Say $_ }
        if ($run.Log -match 'already has a script named vsmod_') {
            Fail "This data.win already has mods in it. Put the game's own data.win back first (rename data.win.original to data.win, or in Steam: Properties > Installed Files > Verify integrity of game files), then run this again. Nothing was changed."
        }
        Fail ('The mods could not be applied, so nothing was changed. The full log is ' + $LogPath)
    }
    if ($src -eq $data) {
        if (Test-Path -LiteralPath $orig) { Remove-Item -LiteralPath $orig -Force }
        Move-Item -LiteralPath $data -Destination $orig
    } else {
        Remove-Item -LiteralPath $data -Force
    }
    Move-Item -LiteralPath $new -Destination $data
    $modSha = Get-Sha256 $data
    $applied = @($modsLines | Where-Object { $_ -match '^\[mods\] applied ' } | ForEach-Object { $_.Substring(15).Trim() })
    Set-Content -LiteralPath $marker -Encoding ASCII -Value @(
        '# Written by the installer of VividStasis_Speed_Multiplier: which data.win is the modded one.',
        ('release=' + $ReleaseId),
        ('original_sha256=' + $srcSha),
        ('modded_sha256=' + $modSha),
        ('mods=' + ($applied -join ', '))
    )
    foreach ($m in $applied) { Say ('Installed: ' + $m) }
    Say 'Done. Start the game as usual: Song Speed is in the Rhythm Play song panel, under Scroll Speed.'
    Say 'To remove the mods, run uninstall-windows.bat.'
}

function Uninstall-Mods {
    $game = Resolve-Game $GamePath
    $data = Join-Path $game 'data.win'
    $orig = Join-Path $game 'data.win.original'
    $new = Join-Path $game 'data.win.new'
    $marker = Join-Path $game 'data.win.mods.txt'
    if (Test-GameRunning) { Fail 'Close the game first.' }
    if (Test-Path -LiteralPath $new) { Remove-Item -LiteralPath $new -Force }
    if (-not (Test-Path -LiteralPath $orig)) {
        if (Test-Path -LiteralPath $marker) { Remove-Item -LiteralPath $marker -Force }
        Say ('There is no data.win.original in ' + $game + ', so there is nothing to put back.')
        Say 'If the game still has the mods, let Steam put its own files back: right-click'
        Say 'vivid/stasis > Properties > Installed Files > Verify integrity of game files.'
        return
    }
    Say 'Checking the game files (this takes a moment)...'
    $info = Read-Marker $marker
    if ($info['modded_sha256'] -and ((Get-Sha256 $data) -eq $info['modded_sha256'])) {
        $installed = @(Get-InstalledMods $info)
        $others = @(Get-OtherMods $installed @(Get-ReleaseMods))
        if ($others.Count -gt 0) {
            Say ''
            Say ("Putting the game's own data.win back also removes: " + ($others -join ', ') + '.')
            Say "To keep that mod, run its own installer afterwards."
            if (-not (Ask 'Remove all the mods? [y/N]' $false)) {
                Say 'Nothing was changed.'
                return
            }
        }
        Remove-Item -LiteralPath $data -Force
        Move-Item -LiteralPath $orig -Destination $data
        Remove-Item -LiteralPath $marker -Force
        if ($installed.Count -gt 0) { Say ('Removed: ' + ($installed -join ', ')) }
        Say "Done: data.win is the game's own again."
        return
    }
    Say 'data.win is not the file this installer made: the game was updated or its files'
    Say 'were checked by Steam since, or the mods were copied in by hand.'
    if (Ask 'Put data.win.original back in its place anyway? [y/N]' $false) {
        Remove-Item -LiteralPath $data -Force
        Move-Item -LiteralPath $orig -Destination $data
        if (Test-Path -LiteralPath $marker) { Remove-Item -LiteralPath $marker -Force }
        Say 'Done: data.win.original is back as data.win.'
    } else {
        Say 'Nothing was changed. In Steam, Properties > Installed Files > Verify integrity'
        Say 'of game files gives the game its own data.win back.'
    }
}

$exitCode = 0
try {
    Say ('VividStasis Speed Multiplier ' + $Release)
    if ($Uninstall) { Uninstall-Mods } else { Install-Mods }
} catch {
    Write-Host ''
    Write-Host ('Error: ' + $_.Exception.Message) -ForegroundColor Red
    $exitCode = 1
}
exit $exitCode
