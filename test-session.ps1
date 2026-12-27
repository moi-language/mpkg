# Run in a fresh Windows PowerShell process. The VM and NTFS are real.
$ErrorActionPreference = 'Stop'
$env:HOME = Join-Path ([IO.Path]::GetTempPath()) ('mpkg ACL ' + [guid]::NewGuid())
$auth = Join-Path $env:HOME '.moilang/auth'
$credential = Join-Path $auth 'official.session'
$user = [Security.Principal.WindowsIdentity]::GetCurrent().User
function Assert-Private($file) {
    $acl = Get-Acl -LiteralPath $file
    $rules = $acl.GetAccessRules($true,$true,[Security.Principal.SecurityIdentifier])
    if (!$acl.AreAccessRulesProtected -or $rules.Count -ne 1 -or $rules[0].IsInherited -or
        $rules[0].IdentityReference -ne $user -or $rules[0].AccessControlType -ne 'Allow' -or
        $rules[0].FileSystemRights -ne 'FullControl' -or $acl.GetOwner([Security.Principal.SecurityIdentifier]) -ne $user) {
        throw "Unexpected permissions on $file"
    }
}
function curl.exe {
    $url = $args[-1]
    $destination = $args[[array]::IndexOf($args,'--output') + 1]
    $global:LASTEXITCODE = 0
    if ($url -ceq 'https://mpkg.aggitech.com/v1/github/device' -and $global:fixture.StartsWith('2')) {
        [IO.File]::WriteAllText($destination,'github_http_525')
        return '503'
    }
    if ($url -ceq 'https://mpkg.aggitech.com/v1/github/client') { $response = 'app-example' }
    elseif ($url -ceq 'https://github.com/login/device/code') {
        $response = 'device_code=' + ('d' * 40) + '&user_code=TEST-CODE&interval=1&expires_in=60'
    }
    elseif ($url -ceq 'https://github.com/login/oauth/access_token') {
        return 'access_token=gho_' + ('x' * 36) + '&token_type=bearer&scope='
    }
    elseif ($url -ceq 'https://mpkg.aggitech.com/v1/github/session') {
        if (($input | Out-String).Trim() -cne ('Authorization: Bearer gho_' + ('x' * 36))) { throw 'Invalid grant' }
        $response = $global:fixture
    }
    elseif ($url -ceq 'https://mpkg.aggitech.com/v1/github/device') { $response = ('d' * 40) + ' TEST-CODE 1 60' }
    elseif ($url -ceq 'https://mpkg.aggitech.com/v1/github/poll') { $response = $global:fixture }
    else {
        Assert-Private $credential
        if (($input | Out-String).Trim() -cne "Authorization: Bearer $global:fixture") { throw 'Invalid header' }
        if ($url -ceq 'https://mpkg.aggitech.com/v1/github/whoami') { $response = 'fixture-owner' }
        elseif ($url -ceq 'https://mpkg.aggitech.com/v1/github/logout') { $response = '' }
        else { throw 'Unexpected request' }
    }
    [IO.File]::WriteAllText($destination,$response)
    $global:LASTEXITCODE = 0
    '200'
}
function Invoke-Client {
    $result = & "$PSScriptRoot/mpkg.ps1" @args
    if ($LASTEXITCODE -ne 0) { throw "mpkg failed with $LASTEXITCODE" }
    return $result
}
try {
    foreach ($digit in '1','2') {
        $global:fixture = $digit * 64
        Invoke-Client login
        Assert-Private $auth
        Assert-Private $credential
        if ([IO.File]::ReadAllText($credential) -cne $global:fixture) { throw 'Wrong session' }
        # Simulate a pre-existing credential readable by Everyone.
        $acl = Get-Acl -LiteralPath $credential
        $everyone = [Security.Principal.SecurityIdentifier]::new('S-1-1-0')
        $acl.AddAccessRule([Security.AccessControl.FileSystemAccessRule]::new($everyone,'Read','Allow'))
        Set-Acl -LiteralPath $credential -AclObject $acl
        if ((Invoke-Client whoami) -cne 'fixture-owner') { throw 'Wrong account' }
        Assert-Private $credential
    }
    Invoke-Client logout
    if (@(Get-ChildItem -Force -LiteralPath $auth).Count) { throw 'Session files remain' }
    Write-Host "PASS Windows PowerShell $($PSVersionTable.PSVersion) owner-only ACL, replacement, repair and logout"
} finally {
    if (Test-Path -LiteralPath $env:HOME) { Remove-Item -LiteralPath $env:HOME -Recurse -Force }
}
