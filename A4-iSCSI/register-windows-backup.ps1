param([switch]$Interactive)

$ErrorActionPreference = 'Stop'
$ProgressPreference = 'SilentlyContinue'
$state = Join-Path $env:LOCALAPPDATA 'BMU024Backup'
$script = Join-Path $state 'backup-windows.ps1'
if (-not (Test-Path -LiteralPath $script -PathType Leaf)) {
    throw 'Install backup-windows.ps1 before registering the task.'
}
$taskName = 'BMU024 Windows Backup'
$user = [Security.Principal.WindowsIdentity]::GetCurrent().Name
$action = New-ScheduledTaskAction -Execute "$PSHOME\powershell.exe" -Argument (
    "-NoProfile -NonInteractive -ExecutionPolicy Bypass -File `"$script`""
)
$trigger = New-ScheduledTaskTrigger -Daily -At '02:00'
$settings = New-ScheduledTaskSettingsSet -StartWhenAvailable -MultipleInstances IgnoreNew
if ($Interactive) {
    $principal = New-ScheduledTaskPrincipal -UserId $user -LogonType Interactive -RunLevel Limited
    Register-ScheduledTask -TaskName $taskName -Action $action -Trigger $trigger `
        -Principal $principal -Settings $settings -Force | Out-Null
} else {
    $credential = Get-Credential -UserName $user -Message 'Windows backup task account'
    if (-not $credential) { throw 'Task credentials are required.' }
    Register-ScheduledTask -TaskName $taskName -Action $action -Trigger $trigger `
        -User $credential.UserName -Password $credential.GetNetworkCredential().Password `
        -RunLevel Limited -Settings $settings -Force | Out-Null
}

