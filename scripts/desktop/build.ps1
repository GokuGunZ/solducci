<#
.SYNOPSIS
Builds the current checkout for the web and installs it as a desktop app.

.DESCRIPTION
Each -Name is an independent install: its own frozen build, port, Chrome
profile (session and cache) and desktop shortcut. Running again with the same
name replaces the build and keeps the profile, so the login survives.

.EXAMPLE
.\scripts\desktop\build.ps1
.EXAMPLE
.\scripts\desktop\build.ps1 -Name "Solducci Test"
#>
param(
    [ValidatePattern('^[A-Za-z0-9][A-Za-z0-9 _-]*(?<! )$')]
    [string]$Name = 'Solducci',
    [string]$Root = (Join-Path $HOME 'SolducciDesktop')
)

$ErrorActionPreference = 'Stop'
$repo = (Resolve-Path (Join-Path $PSScriptRoot '..\..')).Path
$installDir = Join-Path $Root $Name
$appDir = Join-Path $installDir 'app'
$newDir = Join-Path $installDir 'app.new'
$configPath = Join-Path $installDir 'install.json'

# Wraps a PNG in an .ico container, which Windows shortcuts require.
function Convert-PngToIco([string]$Png, [string]$Ico) {
    $data = [IO.File]::ReadAllBytes($Png)
    Add-Type -AssemblyName System.Drawing
    $image = [Drawing.Image]::FromFile($Png)
    $width = $image.Width; $height = $image.Height
    $image.Dispose()
    $writer = New-Object IO.BinaryWriter([IO.File]::Create($Ico))
    try {
        foreach ($v in 0, 1, 1) { $writer.Write([uint16]$v) }
        $writer.Write([byte]($width % 256)); $writer.Write([byte]($height % 256))
        $writer.Write([uint16]0)
        $writer.Write([uint16]1); $writer.Write([uint16]32)
        $writer.Write([uint32]$data.Length); $writer.Write([uint32]22)
        $writer.Write($data)
    } finally { $writer.Close() }
}

if (-not (Test-Path (Join-Path $repo 'assets\dev\.env'))) {
    throw 'Manca assets/dev/.env con SUPABASE_URL e SUPABASE_ANON_KEY.'
}

New-Item -ItemType Directory -Force $installDir | Out-Null
if (Test-Path $newDir) { Remove-Item $newDir -Recurse -Force }

# The port is part of the web origin: keep it, or session and cache are lost.
if (Test-Path $configPath) {
    $port = (Get-Content $configPath -Raw | ConvertFrom-Json).port
} else {
    $used = @(Get-ChildItem $Root -Directory |
        ForEach-Object { Join-Path $_.FullName 'install.json' } |
        Where-Object { Test-Path $_ } |
        ForEach-Object { (Get-Content $_ -Raw | ConvertFrom-Json).port })
    $port = 8790
    while ($used -contains $port) { $port++ }
}

Push-Location $repo
try {
    # "pub get" may rewrite the lockfile: put it back exactly as it was.
    $lock = [IO.File]::ReadAllBytes("$repo\pubspec.lock")
    try {
        flutter build web --release --pwa-strategy=none --no-web-resources-cdn -o $newDir
        $buildExit = $LASTEXITCODE
    } finally {
        [IO.File]::WriteAllBytes("$repo\pubspec.lock", $lock)
    }
    if ($buildExit -ne 0 -or -not (Test-Path "$newDir\main.dart.js")) {
        throw 'Build fallita: la versione installata non e'' stata toccata.'
    }
    $version = (Select-String -Path pubspec.yaml -Pattern '^version:\s*(\S+)').Matches[0].Groups[1].Value
    $commit = git rev-parse --short HEAD
    $branch = git rev-parse --abbrev-ref HEAD
    $dirty = [bool](git status --porcelain --untracked-files=no)
} finally { Pop-Location }

if (Test-Path $appDir) { Remove-Item $appDir -Recurse -Force }
Rename-Item $newDir 'app'

[ordered]@{
    port = $port; version = $version; branch = $branch; commit = $commit
    uncommittedChanges = $dirty; builtAt = (Get-Date -Format s)
} | ConvertTo-Json | Out-File $configPath -Encoding utf8

$launcher = Join-Path $Root 'launch.ps1'
Copy-Item (Join-Path $PSScriptRoot 'launch.ps1') $launcher -Force

$icon = Join-Path $installDir 'app.ico'
Convert-PngToIco "$repo\android\app\src\main\res\mipmap-xxxhdpi\ic_launcher.png" $icon

$shortcutPath = Join-Path ([Environment]::GetFolderPath('Desktop')) "$Name.lnk"
$shortcut = (New-Object -ComObject WScript.Shell).CreateShortcut($shortcutPath)
$shortcut.TargetPath = "$env:SystemRoot\System32\WindowsPowerShell\v1.0\powershell.exe"
$shortcut.Arguments = "-NoProfile -ExecutionPolicy Bypass -WindowStyle Hidden -File `"$launcher`" -Name `"$Name`""
$shortcut.WorkingDirectory = $Root
$shortcut.IconLocation = $icon
$shortcut.WindowStyle = 7
$shortcut.Description = "Solducci $version ($branch $commit)"
$shortcut.Save()

Write-Host "`nInstallata: $Name $version ($branch $commit), porta $port"
Write-Host "Collegamento: $shortcutPath"
