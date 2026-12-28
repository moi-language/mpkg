Import-Module "$PSHOME\Modules\Microsoft.PowerShell.Security\Microsoft.PowerShell.Security.psd1" -ErrorAction Stop
# Host adapter for the Windows VM, which cannot create directories or spawn processes.
# Dependency resolution and the ordered argument vectors come from the Moi client.
$ErrorActionPreference = 'Stop'
if (!$env:HOME) { $env:HOME = $HOME }
$env:MPKG_PROXY = 'https://mpkg.aggitech.com'
$env:MOIL_REGISTRY = $env:MPKG_PROXY
$compiler = if ($env:MOIL) { $env:MOIL } else { 'moil.exe' }
$image = Join-Path $PSScriptRoot 'mpkg.mlbc'
if (!(Test-Path -LiteralPath $image -PathType Leaf)) {
    throw 'Build the client first with moil build Main.moi -o mpkg.mlbc'
}
# The VM owns the GitHub protocol. Its private scratch files carry the
# challenge and registry credential, never command arguments or stdout.
function Get-MpkgAuthDirectory {
    if (![IO.Path]::IsPathRooted($env:HOME)) { throw 'Absolute HOME required' }
    $root = [IO.Directory]::CreateDirectory((Join-Path $env:HOME '.moilang'))
    if ($root.Attributes -band [IO.FileAttributes]::ReparsePoint) { throw 'Invalid mpkg home' }
    $directory = [IO.Directory]::CreateDirectory((Join-Path $root.FullName 'auth'))
    if ($directory.Attributes -band [IO.FileAttributes]::ReparsePoint) { throw 'Invalid mpkg auth directory' }
    $user = [Security.Principal.WindowsIdentity]::GetCurrent().User
    $acl = [Security.AccessControl.DirectorySecurity]::new()
    $acl.SetAccessRuleProtection($true, $false)
    $acl.SetOwner($user)
    $acl.AddAccessRule([Security.AccessControl.FileSystemAccessRule]::new(
        $user, 'FullControl', 'ContainerInherit, ObjectInherit', 'None', 'Allow'))
    [IO.Directory]::SetAccessControl($directory.FullName, $acl)
    return $directory.FullName
}

# File.Replace can preserve the old destination DACL. Protect both files
# explicitly, including credentials left by an earlier installation.
function Protect-MpkgSession([string]$file) {
    $attributes = [IO.File]::GetAttributes($file)
    if ($attributes -band ([IO.FileAttributes]::ReparsePoint -bor [IO.FileAttributes]::Directory)) {
        throw 'Invalid session file'
    }
    $user = [Security.Principal.WindowsIdentity]::GetCurrent().User
    $acl = [Security.AccessControl.FileSecurity]::new()
    $acl.SetOwner($user)
    $acl.SetAccessRuleProtection($true, $false)
    $acl.AddAccessRule([Security.AccessControl.FileSystemAccessRule]::new($user, 'FullControl', 'Allow'))
    [IO.File]::SetAccessControl($file, $acl)
    $actual = Get-Acl -LiteralPath $file
    $rules = $actual.GetAccessRules($true, $true, [Security.Principal.SecurityIdentifier])
    if (!$actual.AreAccessRulesProtected -or $rules.Count -ne 1 -or $rules[0].IdentityReference -ne $user -or
        $rules[0].AccessControlType -ne 'Allow' -or $actual.GetOwner([Security.Principal.SecurityIdentifier]) -ne $user) {
        throw 'Cannot protect mpkg session'
    }
}

function Read-MpkgSession([string]$file) {
    if (![IO.File]::Exists($file) -or ([IO.File]::GetAttributes($file) -band [IO.FileAttributes]::ReparsePoint)) {
        throw 'Run mpkg login first'
    }
    $token = [IO.File]::ReadAllText($file)
    if ($token -cnotmatch '\A[0-9a-f]{64}\z') { throw 'Invalid registry session. Run mpkg login' }
    return $token
}

function Invoke-MpkgSession {
    $arguments = $args
    $auth = Get-MpkgAuthDirectory
    $credential = Join-Path $auth 'official.session'
    if (Test-Path -LiteralPath $credential) { Protect-MpkgSession $credential }
    $work = (New-Item -ItemType Directory -Path (Join-Path $auth ([IO.Path]::GetRandomFileName()))).FullName
    $previous = $env:MPKG_SESSION_DIR
    try {
        $env:MPKG_SESSION_DIR = $work
        $payload = Join-Path $work 'input'
        $body = Join-Path $work 'body'
        $http = @('-q', '--silent', '--show-error', '--globoff', '--proto', '=https',
            '--max-time', '30', '--max-filesize', '4096', '--output', $body, '--write-out', '%{http_code}')
        while ($true) {
            $output = @(& $compiler $image run @arguments)
            $script:clientStatus = $LASTEXITCODE
            if ($script:clientStatus -ne 75) { $output; return }
            if ($output.Count -ne 1) { throw 'Invalid mpkg session request' }
            $plan = $output[0]
            if ($plan -ceq 'SAVE' -and $arguments[0] -ceq 'login') {
                Protect-MpkgSession $payload
                $null = Read-MpkgSession $payload
                if ([IO.File]::Exists($credential)) { [IO.File]::Replace($payload,$credential,[NullString]::Value) }
                else { [IO.File]::Move($payload,$credential) }
                Protect-MpkgSession $credential
                'Signed in with GitHub for 24 hours'
                $script:clientStatus = 0
                return
            }
            if ($plan -ceq 'DELETE' -and $arguments[0] -ceq 'logout') {
                [IO.File]::Delete($credential)
                'Signed out'
                $script:clientStatus = 0
                return
            }
            $url = 'https://mpkg.aggitech.com/v1'
            if ($plan -cmatch '\AAUTH (/github/(?:whoami|logout)|/publish/[a-zA-Z_][a-zA-Z0-9_.]*/[0-9]+\.[0-9]+\.[0-9]+/[0-9a-f]{40})\z') {
                $url += $Matches[1]
                $token = Read-MpkgSession $credential
                $status = "Authorization: Bearer $token" | & curl.exe @http --request POST --header '@-' --url $url
            } elseif ($arguments[0] -ceq 'login' -and $plan -cmatch '\ADIRECT ([1-9][0-9]?) (-|[A-Z0-9-]{6,16})\z') {
                if ($Matches[2] -cne '-') { Write-Host "Open https://github.com/login/device and enter $($Matches[2])" }
                Start-Sleep -Seconds ([int]$Matches[1])
                $grant = & curl.exe -q -fsS --globoff --proto '=https' --max-time 30 --max-filesize 4096 --data-binary "@$payload" --url https://github.com/login/oauth/access_token
                if ($LASTEXITCODE -ne 0) { throw 'GitHub unavailable' }
                if ($grant -cmatch '(?:^|&)error=([a-z_]+)(?:&|$)') {
                    [IO.File]::WriteAllText($body, $Matches[1])
                    $status = '200'
                } elseif ($grant -cmatch '(?:^|&)token_type=bearer(?:&|$)' -and $grant -cnotmatch '(?:^|&)scope=[^&]' -and
                          $grant -cmatch '(?:^|&)access_token=(gho_[A-Za-z0-9_]{20,250})(?:&|$)') {
                    "Authorization: Bearer $($Matches[1])" | & curl.exe @http --request POST --header '@-' --url "$url/github/session" | ForEach-Object { $status = $_ }
                } else { throw 'Invalid GitHub authorization' }
                $grant = $null
                $Matches = $null
            } else {
                if ($plan -ceq 'POST /github/device') {
                    $url += '/github/device'
                } elseif ($plan -ceq 'CLIENT /github/client') {
                    $url += '/github/client'
                } elseif ($plan -ceq 'DEVICE /login/device/code') {
                    $url = 'https://github.com/login/device/code'
                } elseif ($plan -cmatch '\APOLL ([1-9][0-9]?) (-|[A-Z0-9-]{6,16})\z') {
                    if ($Matches[2] -cne '-') { Write-Host "Open https://github.com/login/device and enter $($Matches[2])" }
                    Start-Sleep -Seconds ([int]$Matches[1])
                    $url += '/github/poll'
                } else { throw 'Invalid mpkg session request' }
                $status = & curl.exe @http --data-binary "@$payload" --url $url
            }
            if ($LASTEXITCODE -ne 0 -or $status -cnotmatch '\A[1-5][0-9]{2}\z') { throw 'Registry connection failed' }
            [IO.File]::WriteAllText((Join-Path $work 'status'), $status)
        }
    } finally {
        $env:MPKG_SESSION_DIR = $previous
        Remove-Item -LiteralPath $work -Recurse -Force
    }
}

if ($args.Count -and $args[0] -cin 'login','logout','whoami','publish') {
    Invoke-MpkgSession @args
    exit $script:clientStatus
}
# Only the Moi resolver chooses object names. No credentials or redirects.
function Invoke-MpkgClient {
    $arguments = $args
    $url = "$env:MPKG_PROXY/v1"
    $previous = $env:MPKG_VM_MIRROR
    $mirror = $null
    try {
        $env:MPKG_VM_MIRROR = $null
        if ($arguments.Count -and $arguments[0] -cin 'add','fetch','update','search','metadata','build','run','test','check' -and
            $url -cmatch '^(https://|http://(127\.0\.0\.1|localhost):)') {
            $mirror = (New-Item -ItemType Directory -Path (Join-Path ([IO.Path]::GetTempPath()) ([IO.Path]::GetRandomFileName()))).FullName
            $env:MPKG_VM_MIRROR = $mirror
            $requestFile = Join-Path $mirror 'request'
        }
        while ($true) {
            $output = & $compiler $image run @arguments
            $script:clientStatus = $LASTEXITCODE
            if ($script:clientStatus -ne 1 -or !$mirror -or !(Test-Path -LiteralPath $requestFile)) { $output; return }
            $key = [IO.File]::ReadAllText($requestFile)
            Remove-Item -LiteralPath $requestFile
            if ($key -cnotmatch '\A(index|\.moil-[0-9a-f]{64}-[A-Za-z_][A-Za-z_0-9]{0,95}\.moipkg)\z') { throw 'Invalid object key' }
            $target = Join-Path $mirror $key
            if (Test-Path -LiteralPath $target) { throw 'Repeated object request' }
            & curl.exe -q -fsS --globoff --max-time 30 --max-filesize 2097152 --output $target --url ($url.TrimEnd('/') + '/' + $key)
            if ($LASTEXITCODE -ne 0) { throw "Download failed for $key" }
        }
    } finally {
        $env:MPKG_VM_MIRROR = $previous
        if ($mirror) { Remove-Item -LiteralPath $mirror -Recurse -Force }
    }
}
if ($args.Count -ge 2 -and $args[0] -ceq "install" -and $args[1] -ceq "--native") {
    [Console]::Error.WriteLine("mpkg: native SDK installation currently requires macOS arm64")
    exit 2
}
if ($args.Count -eq 2 -and $args[0] -ceq 'install') {
    New-Item -ItemType Directory -Force -Path 'libs', (Join-Path $env:HOME '.moilang/mlbc') | Out-Null
    $stage = (New-Item -ItemType Directory -Path 'libs/.mpkg-install').FullName
    $pins = Join-Path $stage 'mon.lock'
    $lock = Join-Path (Get-Location).Path 'libs/mon.lock'
    try {
        & $compiler $image run @args
        if ($LASTEXITCODE) { exit $LASTEXITCODE }
        if ([IO.File]::Exists($lock)) { [IO.File]::Replace($pins,$lock,[NullString]::Value) }
        else { [IO.File]::Move($pins,$lock) }
    } finally {
        [IO.File]::Delete($pins)
        [IO.Directory]::Delete($stage)
    }
    exit 0
}
if ($args.Count -eq 2 -and $args[0] -ceq 'new') {
    $name = $args[1]
    & $compiler $image run new --validate $name
    if ($LASTEXITCODE -ne 0) { exit $LASTEXITCODE }
    $directory = New-Item -ItemType Directory -Path $name
    Push-Location -LiteralPath $directory.FullName
    try {
        & $compiler $image run init $name
        $status = $LASTEXITCODE
    } finally { Pop-Location }
    exit $status
}
if ($args.Count -gt 0 -and $args[0] -cin 'build','check','run','test') {
    $plan = $true
    for ($i = 1; $i -lt $args.Count; $i++) {
        if ($args[$i] -ceq '--') { break }
        if ($args[$i] -ceq '--plan') { $plan = $false }
    }
    if ($plan) {
        $request = @($args[0], '--plan')
        if ($args.Count -gt 1) { $request += $args[1..($args.Count-1)] }
        $result = Invoke-MpkgClient @request
        $status = $script:clientStatus
        if ($status -ne 0) { $result; exit $status }
        if ($result.Count -lt 4 -or $result[0] -cne 'formatVersion: 1' -or $result[1] -cne 'commands:') {
            throw 'Invalid mpkg YAML plan'
        }
        $commands = @()
        $command = @()
        foreach ($line in $result[2..($result.Count-1)]) {
            if ($line -ceq ('  - - "' + $args[0] + '"')) {
                if ($command.Count) { $commands += ,$command }
                $command = @($args[0])
            } elseif ($command.Count -and $line -cmatch '^    - "([^"]*)"$') {
                $command += [regex]::Replace($Matches[1], '\\x([0-9a-f]{2})', {
                    param($escape)
                    [char][Convert]::ToInt32($escape.Groups[1].Value,16)
                })
            } else { throw 'Unexpected command in mpkg YAML plan' }
        }
        $commands += ,$command
        foreach ($command in $commands) {
            $driver = $compiler
            if ($command[0] -ceq 'test') {
                $executable = (Get-Command $compiler -CommandType Application -ErrorAction Stop).Source
                $testDriver = Join-Path (Split-Path -Parent $executable) 'moil.ps1'
                if (Test-Path -LiteralPath $testDriver -PathType Leaf) { $driver = $testDriver }
            }
            if ($command[0] -ceq 'run') {
                $work = (New-Item -ItemType Directory -Path (Join-Path ([IO.Path]::GetTempPath()) ([IO.Path]::GetRandomFileName()))).FullName
                try {
                    $app = Join-Path $work 'app.mlbc'
                    & $compiler build $command[1] -o $app
                    if ($LASTEXITCODE) { exit $LASTEXITCODE }
                    $programArgs = @($command | Select-Object -Skip 2)
                    & $compiler $app run @programArgs
                    exit $LASTEXITCODE
                } finally { Remove-Item -LiteralPath $work -Recurse -Force }
            }
            & $driver @command
            if ($LASTEXITCODE -ne 0) { exit $LASTEXITCODE }
        }
        exit 0
    }
}
Invoke-MpkgClient @args
exit $script:clientStatus
