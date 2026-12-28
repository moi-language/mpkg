# Host adapter for the Windows VM, which cannot create directories or spawn processes.
# Dependency resolution and the ordered argument vectors come from the Moi client.
$ErrorActionPreference = 'Stop'
if (!$env:HOME) { $env:HOME = $HOME }
$env:MPKG_PROXY = 'https://mpkg.aggitech.com'
$env:MOIL_REGISTRY = $env:MPKG_PROXY
if ($args.Count -eq 2 -and $args[0] -ceq 'completions' -and $args[1] -ceq 'powershell') {
    @'
Register-ArgumentCompleter -Native -CommandName mpkg,mpkg.cmd,mpkg.ps1 -ScriptBlock {
    param($wordToComplete, $commandAst, $cursorPosition)
    $before = @($commandAst.CommandElements | Where-Object {
        $_.Extent.EndOffset -le ($cursorPosition - $wordToComplete.Length)
    } | ForEach-Object { $_.Extent.Text })
    $command = $before[1]
    $choices = @()
    if ($before.Count -le 1) {
        $choices = 'add','build','check','completions','fetch','help','init','metadata','new','publish','run','schema','search','test','update','withdraw'
    } elseif ($before -contains '--') {
        return
    } elseif ($command -in 'add','withdraw','search' -and
              ($before.Count -eq 2 -or ($before.Count -eq 3 -and $command -ne 'search'))) {
        # Never pass text from the command line to a shell or to the registry.
        $choices = foreach ($row in (& mpkg search 2>$null)) {
            if ($row -cmatch '^([A-Za-z_][A-Za-z0-9_.]*) ([0-9]+\.[0-9]+\.[0-9]+)$') {
                if ($before.Count -eq 2) { $Matches[1] }
                elseif ($before[2] -ceq $Matches[1]) { $Matches[2] }
            }
        }
    } elseif ($command -eq 'schema') {
        $choices = '--registry'
    } elseif ($command -eq 'completions') {
        $choices = 'powershell'
    } elseif ($command -eq 'publish') {
        $choices = '--manifest'
    } elseif ($command -in 'build','check','test','run','fetch','metadata') {
        $choices = @('--locked','--offline')
        if ($command -ne 'fetch') { $choices += '--package' }
        if ($command -in 'build','check','test','run') { $choices += '--plan','--' }
        if ($command -eq 'build') { $choices += '--release' }
        if ($command -eq 'metadata') {
            $choices += '--format-version'
            if ($before[-1] -eq '--format-version') { $choices = '1' }
        }
    }
    $choices | Sort-Object -Unique | Where-Object {
        $_ -and $_.StartsWith($wordToComplete) -and $_ -cnotin $before
    } | ForEach-Object {
        [System.Management.Automation.CompletionResult]::new($_, $_, 'ParameterValue', $_)
    }
}
'@
    exit 0
}
$compiler = if ($env:MOIL) { $env:MOIL } else { 'moil.exe' }
$image = Join-Path $PSScriptRoot 'mpkg.mlbc'
if (!(Test-Path -LiteralPath $image -PathType Leaf)) {
    throw 'Build the client first with moil build Main.moi -o mpkg.mlbc'
}
# Only the Moi resolver chooses object names. No credentials or redirects.
function Invoke-MpkgClient {
    $arguments = $args
    $url = "$env:MPKG_PROXY/v1"
    $previous = $env:MPKG_VM_MIRROR
    $mirror = $null
    try {
        $env:MPKG_VM_MIRROR = $null
        if ($arguments.Count -and $arguments[0] -cin 'add','fetch','update','search','schema','metadata','build','run','test','check' -and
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
            $options = @('-q','-sS','--globoff','--max-time','30','--max-filesize','2097152',
                         '--output',$target,'--write-out','%{http_code}')
            $status = & curl.exe @options --url ($url.TrimEnd('/') + '/' + $key)
            $recovery = Join-Path $mirror 'recovery'
            if (Test-Path -LiteralPath $recovery) {
                $sources = [IO.File]::ReadAllLines($recovery)
                Remove-Item -LiteralPath $recovery
                foreach ($backup in $sources) {
                    if ($LASTEXITCODE -ne 0 -or $status -ne '404' -or $url -cne 'https://mpkg.aggitech.com/v1') { break }
                    if ($backup -cnotmatch '\Ahttps://raw\.githubusercontent\.com/moislang/[A-Za-z_][A-Za-z0-9_.]*/(v[0-9]+\.[0-9]+\.[0-9]+|HEAD)/[A-Za-z_][A-Za-z0-9_]*\.moi\z') {
                        throw 'Invalid recovery URL'
                    }
                    $status = & curl.exe @options --url $backup
                }
            }
            if ($LASTEXITCODE -ne 0 -or $status -ne '200') {
                Write-Error "Download failed for $key (HTTP $status, curl $LASTEXITCODE)" -ErrorAction Continue
                $script:clientStatus = 1
                return
            }
        }
    } finally {
        $env:MPKG_VM_MIRROR = $previous
        if ($mirror) { Remove-Item -LiteralPath $mirror -Recurse -Force }
    }
}
if ($args.Count -eq 2 -and $args[0] -ceq 'install') {
    New-Item -ItemType Directory -Force -Path 'libs', (Join-Path $env:HOME '.moilang/mlbc') | Out-Null
    $stage = (New-Item -ItemType Directory -Path 'libs/.mpkg-install').FullName
    $pins = Join-Path $stage 'mon.lock'
    $lock = Join-Path (Get-Location).Path 'libs/mon.lock'
    try {
        & $compiler $image run @args
        if ($LASTEXITCODE) { exit $LASTEXITCODE }
        if ([IO.File]::Exists($lock)) { [IO.File]::Replace($pins,$lock,$null) }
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
# The registry hashes source bytes. MON is a separate compiler-generated archive.
function Export-MpkgLibraries {
    $root = (Get-Location).Path
    $lock = Join-Path $root 'mod.lock'
    if (![IO.File]::Exists($lock)) { return }
    $libs = Join-Path $root 'libs'
    foreach ($row in [IO.File]::ReadAllLines($lock)) {
        if (!$row) { continue }
        $fields = $row -split ' +'
        if ($fields.Count -lt 4 -or $fields[0] -cnotmatch '^[A-Za-z_][A-Za-z0-9_.]*$') { throw 'Invalid mod.lock' }
        $symbols = $fields[2] -split ','
        $hashes = $fields[3] -split ','
        if ($symbols.Count -ne $hashes.Count) { throw 'Invalid mod.lock exports' }
        [IO.Directory]::CreateDirectory($libs) | Out-Null
        if ([IO.File]::GetAttributes($libs) -band [IO.FileAttributes]::ReparsePoint) { throw 'Invalid libs directory' }
        for ($i = 0; $i -lt $symbols.Count; $i++) {
            $digest = $hashes[$i]
            $symbol = $symbols[$i]
            if ($digest -cnotmatch '^[a-f0-9]{64}$' -or $symbol -cnotmatch '^[A-Za-z_][A-Za-z0-9_]{0,95}$') { throw 'Invalid mod.lock entry' }
            $stem = ".moil-$digest-$symbol"
            $target = Join-Path $libs "$stem.mon"
            $stage = (New-Item -ItemType Directory -Path (Join-Path $libs ([IO.Path]::GetRandomFileName()))).FullName
            try {
                $source = Join-Path $stage "$symbol.moi"
                $archive = Join-Path $stage 'library.mon'
                [IO.File]::Copy((Join-Path $root "$stem.moipkg"),$source)
                $sha = [Security.Cryptography.SHA256]::Create()
                try { $actual = [BitConverter]::ToString($sha.ComputeHash([IO.File]::ReadAllBytes($source))) -replace '-','' }
                finally { $sha.Dispose() }
                if ($actual -ine $digest) { throw "Invalid SHA-256 for $symbol" }
                $result = & $compiler mon pack $fields[0] $source -o $archive
                if ($LASTEXITCODE) { throw "Cannot pack $symbol with moil mon pack. $result" }
                $unit = & $compiler mon inspect $archive
                if ($LASTEXITCODE -or $unit -cne "$($fields[0]).$symbol") { throw "Invalid MON for $symbol" }
                if ([IO.File]::Exists($target)) {
                    if ([IO.File]::GetAttributes($target) -band [IO.FileAttributes]::ReparsePoint) { throw "Invalid link $target" }
                    [IO.File]::Replace($archive,$target,[NullString]::Value)
                } else { [IO.File]::Move($archive,$target) }
            } finally { Remove-Item -LiteralPath $stage -Recurse -Force }
        }
    }
}

Invoke-MpkgClient @args
if ($script:clientStatus -eq 0 -and $args.Count -gt 0 -and $args[0] -cin 'add','fetch','update') {
    Export-MpkgLibraries
}
exit $script:clientStatus
