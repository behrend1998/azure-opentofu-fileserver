<#
.SYNOPSIS
    Automatisiert Init, Plan, Apply, Outputs und Destroy für den OpenTofu-Stack "tofuparty".

.EXAMPLE
    .\Deploy-Tofuparty.ps1 -Action Plan -Location germanywestcentral
.EXAMPLE
    .\Deploy-Tofuparty.ps1 -Action Apply -Location francecentral -NamePrefix copyparty-jan
.EXAMPLE
    .\Deploy-Tofuparty.ps1 -Action Destroy -NamePrefix copyparty-jan
#>

[CmdletBinding(SupportsShouldProcess = $true)]
param(
    [Parameter()]
    [ValidateSet('Plan', 'Apply', 'Destroy', 'Outputs')]
    [string]$Action = 'Plan',

    [Parameter()]
    [string]$Location = 'francecentral',

    [Parameter()]
    [string]$NamePrefix = 'copyparty-jan',

    [Parameter()]
    [switch]$AutoApprove
)

$ErrorActionPreference = 'Stop'

function Get-TofuExecutable {
    $tofuCmd = Get-Command -Name 'tofu' -ErrorAction SilentlyContinue
    if ($tofuCmd) {
        return $tofuCmd.Source
    }

    $wingetPath = Join-Path -Path $env:LOCALAPPDATA -ChildPath 'Microsoft\WinGet\Packages'
    if (Test-Path -Path $wingetPath) {
        $searchParams = @{
            Path        = $wingetPath
            Filter      = 'tofu.exe'
            Recurse     = $true
            ErrorAction = 'SilentlyContinue'
        }
        $found = Get-ChildItem @searchParams | Select-Object -First 1
        if ($found) {
            return $found.FullName
        }
    }

    throw 'OpenTofu (tofu.exe) wurde nicht gefunden. Bitte mit "winget install --id OpenTofu.Tofu -e" installieren.'
}

function Test-AzureLogin {
    Write-Host '[1/3] Prüfe Azure-CLI-Anmeldung...' -ForegroundColor Cyan
    $accountJson = & az account show 2>&1
    if ($LASTEXITCODE -ne 0) {
        throw 'Nicht bei Azure angemeldet. Bitte zuerst "az login" ausführen.'
    }

    $account = $accountJson | ConvertFrom-Json
    Write-Host "      Aktiv: $($account.name) ($($account.user.name))" -ForegroundColor Green
}

function Show-TofuOutputs {
    Write-Host ''
    Write-Host '=== Zugangsdaten & URL ===' -ForegroundColor Yellow
    Write-Host 'URL:' -ForegroundColor Cyan
    tofu output -raw app_url
    Write-Host ''
    Write-Host 'Admin-Login:' -ForegroundColor Cyan
    tofu output admin_login
    Write-Host 'Consumer-Login:' -ForegroundColor Cyan
    tofu output consumer_login
}

try {
    Push-Location -Path $PSScriptRoot

    $tofuPath = Get-TofuExecutable
    $tofuDir = Split-Path -Path $tofuPath -Parent
    if ($env:PATH -notlike "*$tofuDir*") {
        $env:PATH = "$tofuDir;$env:PATH"
    }

    Test-AzureLogin

    if (-not (Test-Path -Path (Join-Path -Path $PSScriptRoot -ChildPath '.terraform'))) {
        Write-Host '[2/3] Initialisiere OpenTofu (tofu init)...' -ForegroundColor Cyan
        tofu init
        if ($LASTEXITCODE -ne 0) {
            throw 'tofu init ist fehlgeschlagen.'
        }
    }
    else {
        Write-Host '[2/3] OpenTofu ist bereits initialisiert.' -ForegroundColor Green
    }

    $varArgs = @(
        "-var=location=$Location",
        "-var=name_prefix=$NamePrefix"
    )

    Write-Host "[3/3] Starte Aktion '$Action' (Region: $Location, Prefix: $NamePrefix)..." -ForegroundColor Cyan

    switch ($Action) {
        'Plan' {
            tofu plan @varArgs
            if ($LASTEXITCODE -ne 0) { throw 'tofu plan ist fehlgeschlagen.' }
        }
        'Apply' {
            if ($PSCmdlet.ShouldProcess("$NamePrefix in $Location", 'OpenTofu Apply')) {
                $applyArgs = @('apply') + $varArgs
                if ($AutoApprove) { $applyArgs += '-auto-approve' }
                tofu @applyArgs
                if ($LASTEXITCODE -ne 0) { throw 'tofu apply ist fehlgeschlagen.' }
                Show-TofuOutputs
            }
        }
        'Destroy' {
            if ($PSCmdlet.ShouldProcess("$NamePrefix in $Location", 'OpenTofu Destroy')) {
                $destroyArgs = @('destroy') + $varArgs
                if ($AutoApprove) { $destroyArgs += '-auto-approve' }
                tofu @destroyArgs
                if ($LASTEXITCODE -ne 0) { throw 'tofu destroy ist fehlgeschlagen.' }
            }
        }
        'Outputs' {
            Show-TofuOutputs
        }
    }

    Write-Host ''
    Write-Host "Fertig! Aktion '$Action' erfolgreich abgeschlossen." -ForegroundColor Green
}
catch {
    Write-Error "Fehler bei der Ausführung: $_"
    exit 1
}
finally {
    Pop-Location
}
