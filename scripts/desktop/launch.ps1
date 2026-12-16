# Serves one installed Solducci web build on localhost and opens it in a
# dedicated Chrome window. The server stops when that Chrome is closed.
# Installed next to the builds by build.ps1; normally started by the shortcut.
param([Parameter(Mandatory)][string]$Name)

$ErrorActionPreference = 'Stop'

function Show-Failure([string]$Message) {
    Add-Type -AssemblyName System.Windows.Forms
    [void][System.Windows.Forms.MessageBox]::Show($Message, $Name, 'OK', 'Error')
}

function Get-ChromePath {
    foreach ($hive in 'HKCU:', 'HKLM:') {
        $key = "$hive\SOFTWARE\Microsoft\Windows\CurrentVersion\App Paths\chrome.exe"
        if (Test-Path $key) {
            $path = (Get-ItemProperty $key).'(default)'
            if ($path -and (Test-Path $path)) { return $path }
        }
    }
    throw 'Google Chrome non trovato.'
}

# The Chrome main process that owns our profile, if any.
function Get-ProfileChrome {
    Get-CimInstance Win32_Process -Filter "Name = 'chrome.exe'" |
        Where-Object {
            $_.CommandLine -and
            $_.CommandLine.Contains("--user-data-dir=$profileDir") -and
            -not $_.CommandLine.Contains('--type=')
        } |
        ForEach-Object { Get-Process -Id $_.ProcessId -ErrorAction SilentlyContinue } |
        Select-Object -First 1
}

$mimeTypes = @{
    '.html' = 'text/html; charset=utf-8'
    '.js'   = 'text/javascript; charset=utf-8'
    '.mjs'  = 'text/javascript; charset=utf-8'
    '.json' = 'application/json; charset=utf-8'
    '.css'  = 'text/css; charset=utf-8'
    '.wasm' = 'application/wasm'
    '.png'  = 'image/png'
    '.jpg'  = 'image/jpeg'
    '.jpeg' = 'image/jpeg'
    '.webp' = 'image/webp'
    '.svg'  = 'image/svg+xml'
    '.ico'  = 'image/x-icon'
    '.ttf'  = 'font/ttf'
    '.otf'  = 'font/otf'
    '.woff2' = 'font/woff2'
}

function Send-Response($Context) {
    $response = $Context.Response
    try {
        # Always revalidate, so a new build is picked up on the next launch.
        $response.Headers['Cache-Control'] = 'no-cache'
        $urlPath = [Uri]::UnescapeDataString($Context.Request.Url.AbsolutePath)

        if ($urlPath -eq '/__solducci') {
            $bytes = [Text.Encoding]::UTF8.GetBytes($Name)
            $response.ContentType = 'text/plain; charset=utf-8'
        } else {
            if ($urlPath.EndsWith('/')) { $urlPath += 'index.html' }
            $file = [IO.Path]::GetFullPath($appDir + $urlPath)
            $inside = $file.StartsWith("$appDir\", [StringComparison]::OrdinalIgnoreCase)
            if (-not $inside -or -not [IO.File]::Exists($file)) {
                $response.StatusCode = 404
                return
            }
            $bytes = [IO.File]::ReadAllBytes($file)
            $type = $mimeTypes[[IO.Path]::GetExtension($file).ToLowerInvariant()]
            if (-not $type) { $type = 'application/octet-stream' }
            $response.ContentType = $type
        }
        $response.ContentLength64 = $bytes.Length
        if ($Context.Request.HttpMethod -ne 'HEAD') {
            $response.OutputStream.Write($bytes, 0, $bytes.Length)
        }
    } catch {
        # A malformed path or a request the browser abandoned: keep serving.
    } finally {
        try { $response.Close() } catch {}
    }
}

$listener = $null
try {
    $installDir = Join-Path $PSScriptRoot $Name
    $appDir = [IO.Path]::GetFullPath((Join-Path $installDir 'app'))
    $profileDir = Join-Path $installDir 'profile'
    $port = (Get-Content (Join-Path $installDir 'install.json') -Raw | ConvertFrom-Json).port
    $url = "http://localhost:$port/"
    $chrome = Get-ChromePath
    $chromeArgs = "--app=$url `"--user-data-dir=$profileDir`" --no-first-run " +
        '--no-default-browser-check --disable-background-mode'

    $listener = New-Object System.Net.HttpListener
    $listener.Prefixes.Add($url)
    try {
        $listener.Start()
    } catch {
        $listener = $null
        $owner = ''
        try {
            $owner = (Invoke-WebRequest "${url}__solducci" -UseBasicParsing -TimeoutSec 5).Content
        } catch {}
        if ($owner -ne $Name) {
            throw "La porta $port e' usata da un altro programma. Chiudilo e riprova."
        }
        # Already running: just open another window on the same profile.
        Start-Process $chrome $chromeArgs
        return
    }

    $browser = Start-Process $chrome $chromeArgs -PassThru
    $pending = $listener.GetContextAsync()
    while ($true) {
        if ($pending.Wait(500)) {
            Send-Response $pending.Result
            $pending = $listener.GetContextAsync()
        } elseif ($browser.HasExited) {
            # Chrome hands over to an instance left open on this profile, if any.
            $browser = Get-ProfileChrome
            if (-not $browser) { break }
        }
    }
} catch {
    Show-Failure $_.Exception.Message
} finally {
    if ($listener) { $listener.Close() }
}
