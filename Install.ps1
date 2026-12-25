# Outfit-Bag installer: finds your GTA VI launcher and game by itself, copies the mod there and, if needed, links the game folder.
# Works offline, needs no admin rights and changes no game file.
# Also: Install.ps1 -Runner <folder> -Game <folder> -Yes (asks nothing)   -Look <folders> (where to search)
param([string]$Runner, [string]$Game, [switch]$Yes, [string[]]$Look)
$ErrorActionPreference = 'Stop'
$here = $PSScriptRoot
$lines = New-Object System.Collections.ArrayList
function Say($text, $color = 'Gray') {
    Write-Host $text -ForegroundColor $color
    [void]$lines.Add($text)
}
# What happened, for asking for help. Your Windows user name is left out.
function Save-Log {
    $text = ($lines -join "`r`n")
    if ($env:USERPROFILE) { $text = $text -replace [regex]::Escape($env:USERPROFILE), '%USERPROFILE%' }
    try { Set-Content -LiteralPath (Join-Path $here 'install-log.txt') -Value $text -Encoding UTF8 } catch { }
}
function Stop-Install($text) {
    Say "`n$text" 'Red'
    Say 'Need help? Send the file install-log.txt from this folder.'
    Save-Log
    exit 1
}
trap {
    $why = $_.Exception.Message
    if ($_.Exception -is [UnauthorizedAccessException]) { $why = "Windows did not allow writing there. Move the launcher out of a protected folder such as Program Files, or check your antivirus. ($why)" }
    Stop-Install "Something went wrong: $why`nYou can run Install.cmd again; it does no harm."
}
function Has($folder, $file) { [bool]($folder -and (Test-Path -LiteralPath ([IO.Path]::Combine($folder, $file)))) }
function Test-Runner($folder) { (Has $folder 'plugins\vise-luau.asi') -and @(Get-ChildItem -LiteralPath $folder -Filter *.exe -File -ErrorAction SilentlyContinue).Count -gt 0 }
function Test-Game($folder) { Has $folder 'data\ttdb\props\ttdb_props_1_3.ttpf' }
# A nearly right folder is good enough: the one above, "plugins", "data" and so on
function Find-Near($folder, $test, $below) {
    if (-not $folder -or -not (Test-Path -LiteralPath $folder -PathType Container)) { return $null }
    $folder = (Resolve-Path -LiteralPath $folder).ProviderPath
    $try = @($folder)
    foreach ($b in $below) { $try += [IO.Path]::Combine($folder, $b) }
    $up = Split-Path $folder
    if ($up) { $try += $up; $up2 = Split-Path $up; if ($up2) { $try += $up2 } }
    foreach ($t in $try) { if (& $test $t) { return (Resolve-Path -LiteralPath $t).ProviderPath.TrimEnd('\') } }
    foreach ($d in @(Get-ChildItem -LiteralPath $folder -Directory -ErrorAction SilentlyContinue)) {
        foreach ($t in @($d.FullName) + @($below | ForEach-Object { [IO.Path]::Combine($d.FullName, $_) })) { if (& $test $t) { return $t.TrimEnd('\') } }
    }
    return $null
}
function Find-Runner($folder) { Find-Near $folder ${function:Test-Runner} @('bin') }
function Find-Game($folder) { Find-Near $folder ${function:Test-Game} @('Game') }
function Read-Folder($text) {
    if ($Yes) { Stop-Install "$text`nNot found, and nothing may be asked." }
    Add-Type -AssemblyName System.Windows.Forms
    $d = New-Object System.Windows.Forms.FolderBrowserDialog
    $d.Description = $text
    $d.ShowNewFolderButton = $false
    $top = New-Object System.Windows.Forms.Form -Property @{ TopMost = $true }
    if ($d.ShowDialog($top) -ne 'OK') { Stop-Install 'Cancelled. Nothing was installed.' }
    $d.SelectedPath
}
# Looks a few folders deep in the usual places, for a few seconds at most, and never follows links
function Search-Folders($test, $seconds) {
    $clock = [Diagnostics.Stopwatch]::StartNew()
    $places = @()
    if ($Look) { $places = $Look } else {
        $up = Split-Path $here
        for ($i = 0; $i -lt 2 -and $up; $i++) { $places += $up; $up = Split-Path $up }
        if ($env:USERPROFILE) {
            $places += [IO.Path]::Combine($env:USERPROFILE, 'Downloads'), [Environment]::GetFolderPath('Desktop'), [IO.Path]::Combine($env:USERPROFILE, 'Desktop'), [Environment]::GetFolderPath('MyDocuments'), [IO.Path]::Combine($env:USERPROFILE, 'Games')
        }
        $places += [IO.DriveInfo]::GetDrives() | Where-Object { $_.DriveType -eq 'Fixed' -and $_.IsReady } | ForEach-Object { $_.RootDirectory.FullName }
    }
    $skip = 'Windows', 'ProgramData', '$Recycle.Bin', 'System Volume Information', 'node_modules', 'AppData', 'Recovery', 'PerfLogs'
    $queue = New-Object System.Collections.Queue
    $seen = @{}
    foreach ($p in $places) { if ($p) { $queue.Enqueue(@($p, 0)) } }
    $found = @()
    while ($queue.Count -and $clock.Elapsed.TotalSeconds -lt $seconds) {
        $dir, $deep = $queue.Dequeue()
        $key = $dir.TrimEnd('\').ToLower()
        if ($seen.ContainsKey($key) -and $seen[$key] -le $deep) { continue }
        $again = $seen.ContainsKey($key)
        $seen[$key] = $deep
        if (-not $again -and (& $test $dir)) { $found += $dir.TrimEnd('\'); continue }
        if ($deep -ge 4) { continue }
        try {
            foreach ($d in (New-Object IO.DirectoryInfo $dir).GetDirectories()) {
                if (($d.Attributes -band [IO.FileAttributes]::ReparsePoint) -or $skip -contains $d.Name) { continue }
                $queue.Enqueue(@($d.FullName, ($deep + 1)))
            }
        } catch { }
    }
    return $found
}
function Pick($what, $list) {
    if ($list.Count -eq 1) {
        Say "`nFound your $what`:`n  $($list[0])" 'Cyan'
        if ($Yes) { return $list[0] }
        $a = Read-Host 'Use it? Press Enter for yes, or type N to choose another folder'
        if ($a -match '^\s*n') { return $null }
        return $list[0]
    }
    Say "`nFound more than one ${what}:" 'Cyan'
    for ($i = 0; $i -lt $list.Count; $i++) { Say "  $($i + 1)  $($list[$i])" }
    if ($Yes) { Stop-Install "More than one $what, and nothing may be asked." }
    while ($true) {
        $a = (Read-Host "Type its number and press Enter, or 0 to choose another folder").Trim()
        if ($a -eq '0') { return $null }
        $n = 0
        if ([int]::TryParse($a, [ref]$n) -and $n -ge 1 -and $n -le $list.Count) { return $list[$n - 1] }
    }
}

$version = '?'
if (Has $here 'scripts\outfit_bag.luau') {
    $m = Select-String -LiteralPath (Join-Path $here 'scripts\outfit_bag.luau') -Pattern 'log\("(?:Outfit-Bag|version) ([0-9.]+)' | Select-Object -Last 1
    if ($m) { $version = $m.Matches[0].Groups[1].Value }
}
Say "Outfit-Bag $version" 'White'
$parts = @('mods\stream\addon', 'mods\textures\outfit_bag', 'scripts\outfit_bag', 'scripts\outfit_bag.luau')
if (Has $here 'plugins\outfit-bag-ammo.asi') { $parts += 'plugins\outfit-bag-ammo.asi' }
foreach ($part in $parts) {
    if (-not (Has $here $part)) { Stop-Install "$part is missing beside the installer. Right-click the ZIP, choose `"Extract All`", and run Install.cmd in the new folder." }
}

# ---- 1. The launcher ----
if ($Runner) {
    $near = Find-Runner $Runner
    if (-not $near) { Stop-Install "There is no launcher with VISE in $Runner. Nothing was installed." }
    $Runner = $near
} else {
    Say 'Looking for your launcher (a few seconds)...'
    $list = @()
    if (-not $Look) {
        $list += Get-Process -ErrorAction SilentlyContinue | ForEach-Object { try { if ($_.Path) { Split-Path $_.Path } } catch { } } | Select-Object -Unique | Where-Object { Test-Runner $_ }
        $up = $here
        while ($up) { if (Test-Runner $up) { $list += $up }; $up = Split-Path $up }
    }
    $list += Search-Folders ${function:Test-Runner} 12
    $list = @($list | Where-Object { $_ } | ForEach-Object { $_.TrimEnd('\') } | Sort-Object -Unique)
    if ($list.Count) { $Runner = Pick 'launcher' $list } else { Say "`nYour launcher was not found by itself. Please choose its folder in the window that opens." 'Yellow' }
    while (-not $Runner) {
        $picked = Read-Folder 'Choose the folder of your GTA VI launcher (for example LarpMoreBetter).'
        $Runner = Find-Runner $picked
        if (-not $Runner) { Say "There is no launcher with VISE in $picked. Try another folder, or press Cancel." 'Yellow' }
    }
}
$old = @('plugins\vise-vfs.asi', 'plugins\vise-textures.asi', 'scripts\lib\body_prop.luau', 'scripts\lib\ui_kit.luau' | Where-Object { -not (Has $Runner $_) })
if ($old) { Stop-Install "The VISE in this launcher is too old or not complete. Install VISE 0.9.5 there first, then run this again.`nLauncher: $Runner`nMissing: $($old -join ', ')`nNothing was installed." }
$running = Get-Process -ErrorAction SilentlyContinue | Where-Object { try { $_.Path -and $_.Path.StartsWith("$Runner\", [StringComparison]::OrdinalIgnoreCase) } catch { $false } }
if ($running) { Stop-Install 'The game is running. Close it, then run Install.cmd again. Nothing was installed.' }

# ---- 2. The game: vise-textures wants it beside the launcher's .exe, or as a folder "game" next to the launcher's folder ----
$link = [IO.Path]::Combine((Split-Path $Runner), 'game')
$makeLink, $dropLink = $false, $false
if (-not (Test-Game $Runner) -and -not (Test-Game $link)) {
    $item = Get-Item -LiteralPath $link -Force -ErrorAction SilentlyContinue
    if ($item) {
        if ($item.Attributes -band [IO.FileAttributes]::ReparsePoint) { $dropLink = $true } # a link to nowhere, or to the wrong folder
        elseif (@(Get-ChildItem -LiteralPath $link -Force).Count -eq 0) { $dropLink = $true } # an empty folder
        else { Stop-Install "There is a folder called `"game`" next to your launcher that is not GTA VI. Rename it, then run Install.cmd again.`n  $link`nNothing was installed." }
    }
    if ($Game) {
        $near = Find-Game $Game
        if (-not $near) { Stop-Install "$Game is not the GTA VI folder (data\ttdb is missing). Nothing was installed." }
        $Game = $near
    } else {
        foreach ($toml in [IO.Path]::Combine((Split-Path $Runner), 'lmb.toml'), [IO.Path]::Combine($Runner, 'lmb.toml')) {
            if ($Game -or -not (Test-Path -LiteralPath $toml)) { continue }
            $m = Select-String -LiteralPath $toml -Encoding UTF8 -Pattern '^\s*game_dir\s*=\s*(?:"([^"]*)"|''([^'']*)'')' | Select-Object -First 1
            if ($m) {
                $path = if ($m.Matches[0].Groups[2].Success) { $m.Matches[0].Groups[2].Value } else { $m.Matches[0].Groups[1].Value -replace '\\\\', '\' }
                if ($path) { $Game = Find-Game $path }
            }
        }
        if ($Game) { Say "`nYour game (from the launcher's settings):`n  $Game" 'Cyan' }
        else {
            Say "`nLooking for your game (a few seconds)..."
            $list = @(Search-Folders ${function:Test-Game} 12 | Sort-Object -Unique)
            if ($list.Count) { $Game = Pick 'GTA VI folder' $list } else { Say 'Your game was not found by itself. Please choose its folder in the window that opens.' 'Yellow' }
        }
        while (-not $Game) {
            $picked = Read-Folder 'Choose your GTA VI game folder: the one with "data", "common.rpf" and "levels.rpf" in it.'
            $Game = Find-Game $picked
            if (-not $Game) { Say "$picked is not the GTA VI folder. Try another folder, or press Cancel." 'Yellow' }
        }
    }
    $makeLink = $true
}

# ---- 3. Copy ----
Say "`nInstalling..."
$script = Join-Path $Runner 'scripts\outfit_bag.luau'
if ((Test-Path -LiteralPath $script) -and (Get-FileHash -LiteralPath $script).Hash -ne (Get-FileHash -LiteralPath (Join-Path $here 'scripts\outfit_bag.luau')).Hash) {
    Copy-Item -LiteralPath $script "$script.old" -Force
    Say 'Your previous script is kept as scripts\outfit_bag.luau.old'
}
$count = 0
foreach ($part in $parts) {
    $from = Join-Path $here $part
    $to = Join-Path $Runner $part
    $files = @(Get-ChildItem -LiteralPath $from -File)
    $folder = if ($part -like '*.luau' -or $part -like '*.asi') { Split-Path $to } else { $to }
    New-Item -ItemType Directory -Force $folder | Out-Null
    foreach ($f in $files) {
        $new = Join-Path $folder $f.Name
        Copy-Item -LiteralPath $f.FullName $new -Force
        Unblock-File -LiteralPath $new -ErrorAction SilentlyContinue
        if (-not (Test-Path -LiteralPath $new) -or (Get-Item -LiteralPath $new).Length -ne $f.Length) { Stop-Install "$($f.Name) was not copied completely. Is the disk full, or did an antivirus stop it? Run Install.cmd again." }
        $count++
    }
}
if ($makeLink) {
    if ($dropLink) { [IO.Directory]::Delete($link) } # only ever a link or an empty folder: this can't delete files
    $null = cmd /c mklink /J "$link" "$Game"
    if (-not (Test-Game $link)) { Stop-Install "The link to your game folder could not be made:`n  $link" }
    Say 'Linked your game folder next to the launcher, so the bags get their colors. To undo, delete only the link "game".'
}

# ---- 4. Copied by hand to a wrong place before? Only this mod's own files are tidied, and they go into a folder, not away ----
$wrong = @()
foreach ($d in '', 'plugins', 'scripts', 'mods', 'addon', 'stream', 'stream\addon', 'plugins\addon', 'plugins\stream', 'plugins\stream\addon', 'plugins\mods\stream\addon', 'scripts\addon', 'scripts\stream', 'scripts\stream\addon', 'scripts\mods\stream\addon', 'mods\addon', 'mods\stream') {
    $dir = [IO.Path]::Combine($Runner, $d)
    if (Test-Path -LiteralPath $dir) { $wrong += @(Get-ChildItem -LiteralPath $dir -File -ErrorAction SilentlyContinue | Where-Object { $_.Name -match '^obag_.*\.(zdr|ztyp|zcd)$' -or ($_.Name -eq 'outfit_bag.luau' -and $d -ne 'scripts') }) }
}
if ($wrong.Count) {
    $box = Join-Path $Runner 'outfit-bag-misplaced'
    foreach ($f in $wrong) {
        $to = Join-Path $box $f.DirectoryName.Substring($Runner.Length).TrimStart('\')
        New-Item -ItemType Directory -Force $to | Out-Null
        Move-Item -LiteralPath $f.FullName (Join-Path $to $f.Name) -Force
    }
    Say "$($wrong.Count) of the mod's files were in the wrong place. They are now in outfit-bag-misplaced, which you can delete."
}
Say "`nDone. Outfit-Bag $version is installed ($count files)." 'Green'
Say "  $Runner"
Say "`nNow start the game, open a car's trunk, stand at it and press B." 'Green'
Save-Log
exit 0
