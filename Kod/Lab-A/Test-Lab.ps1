#Requires -Version 7.2
[CmdletBinding()]
param(
    [string]$StatePath = (Join-Path $PSScriptRoot 'state'),
    [string]$EvidencePath,
    [switch]$IncludeWindows,
    [string]$Client2PasswordFile,
    [string]$VmPrefix = 'LabA',
    [string]$Client2User = 'labstudent'
)
$ErrorActionPreference = 'Stop'
$PSNativeCommandUseErrorActionPreference = $false
$state = (Resolve-Path -LiteralPath $StatePath).Path
$sshConfig = Join-Path $state 'ssh_config'
if (-not (Test-Path -LiteralPath $sshConfig)) { throw 'Run Build-Lab.ps1 before collecting evidence.' }
if (-not $EvidencePath) {
    $EvidencePath = Join-Path $state "evidence-$(Get-Date -Format 'yyyyMMdd-HHmmss-fff')"
}
$evidence = (New-Item -ItemType Directory $EvidencePath).FullName
if ($Client2PasswordFile) {
    $Client2PasswordFile = (Resolve-Path -LiteralPath $Client2PasswordFile).Path
    $vbox = (Get-Command VBoxManage.exe -ErrorAction SilentlyContinue).Source
    if (-not $vbox) { $vbox = Join-Path $env:ProgramFiles 'Oracle/VirtualBox/VBoxManage.exe' }
    if (-not (Test-Path -LiteralPath $vbox)) { throw 'VirtualBox is required to collect Client2 evidence remotely.' }
}

function Run-Guest($NodeName, $Command) {
    $result = & ssh.exe -F $sshConfig $NodeName $Command 2>&1
    $status = $LASTEXITCODE
    if ($status -ne 0) { throw "$NodeName exited with status $status.`n$($result -join "`n")" }
    $result
}
function Save-Evidence($Name, $NodeName, $Command) {
    $file = Join-Path $evidence "$Name.txt"
    @("node=$NodeName timestamp=$(Get-Date -Format o)", "command=$Command") | Set-Content -LiteralPath $file -Encoding utf8
    try {
        $result = @(Run-Guest $NodeName $Command)
        $result | Add-Content -LiteralPath $file -Encoding utf8
        Write-Host "Saved $Name.txt"
        $result
    } catch {
        $_ | Out-String | Add-Content -LiteralPath $file -Encoding utf8
        throw
    }
}
function Wait-Guest($NodeName) {
    $deadline = [DateTime]::UtcNow.AddMinutes(12)
    do {
        try {
            Run-Guest $NodeName 'test -f /var/lib/lab-a-provisioned' | Out-Null
            return
        } catch {
            $detail = $_
        }
        Start-Sleep -Seconds 5
    } while ([DateTime]::UtcNow -lt $deadline)
    throw "$NodeName did not finish first-boot provisioning. Last response: $detail"
}
function Assert-Throughput($Profile, $Result) {
    $successes = @($Result -match 'http=200 bytes=16777216 ').Count
    if ($successes -eq 0 -or ($Profile -eq 'baseline' -and $successes -ne 3)) {
        throw "$Profile recorded $successes complete payload transfers. See the raw measurement output."
    }
}
function Measure-Windows($Profile) {
    if ($Client2PasswordFile) {
        $source = Get-Content -LiteralPath (Join-Path $PSScriptRoot 'client2/Test-Client2.ps1') -Raw
        $command = "`$ProgressPreference = 'SilentlyContinue'`n& {`n$source`n} -Profile $Profile"
        $encoded = [Convert]::ToBase64String([Text.Encoding]::Unicode.GetBytes($command))
        $powershell = 'C:\Windows\System32\WindowsPowerShell\v1.0\powershell.exe'
        $file = Join-Path $evidence "Client2-$Profile.txt"
        & $vbox guestcontrol "$VmPrefix-Client2" run "--exe=$powershell" "--username=$Client2User" "--passwordfile=$Client2PasswordFile" --profile --wait-stdout --wait-stderr --timeout=720000 -- -NoProfile -NonInteractive -ExecutionPolicy Bypass -EncodedCommand $encoded 2>&1 | Set-Content -LiteralPath $file -Encoding utf8
        $status = $LASTEXITCODE
        Write-Host "Saved Client2-$Profile.txt"
        if ($status -ne 0) { throw "Client2 $Profile exited with status $status. See $file." }
        Assert-Throughput $Profile @(Get-Content -LiteralPath $file)
    } elseif ($IncludeWindows) {
        [void](Read-Host "Run the $Profile script on Client2. Press Enter here after it finishes")
    }
}

foreach ($node in 'Router','Server1','Server2','Client1') { Wait-Guest $node }
Run-Guest Router 'sudo lab-netem off' | Out-Null
Save-Evidence '01-router-addresses-firewall' Router 'ip -br -4 addr; ip -4 route; sysctl net.ipv4.ip_forward; sudo nft list ruleset' | Out-Null
Save-Evidence '02-service-settings' Server1 'systemctl is-active lab-notes && systemctl is-enabled lab-notes && systemctl show lab-notes -p User -p Restart -p MemoryMax -p CPUQuotaPerSecUSec -p NoNewPrivileges -p ProtectSystem -p PrivateTmp' | Out-Null
Save-Evidence '03-linux-client-scenario' Client1 'lab-smoke' | Out-Null
Save-Evidence '04-firewall-drop-log-and-nat' Router "sudo journalctl -k -b --no-pager | grep 'LAB forward drop:' && sudo nft list chain ip lab_nat postrouting" | Out-Null
Assert-Throughput baseline (Save-Evidence '05-client1-baseline' Client1 'lab-measure baseline')
Measure-Windows baseline
try {
    Save-Evidence '06-netem-settings' Router 'sudo lab-netem on' | Out-Null
    Assert-Throughput impaired (Save-Evidence '07-client1-impaired' Client1 'lab-measure impaired')
    Measure-Windows impaired
    Save-Evidence '08-netem-counters' Router 'sudo lab-netem show' | Out-Null
} finally {
    Save-Evidence '09-netem-cleanup' Router 'sudo lab-netem off' | Out-Null
}
Save-Evidence '10-service-restart' Server1 @'
set -eu
before=$(systemctl show lab-notes -p MainPID --value)
test "$before" -gt 1
sudo kill -KILL "$before"
for attempt in $(seq 1 20); do
    after=$(systemctl show lab-notes -p MainPID --value)
    if [ "$after" -gt 1 ] && [ "$after" != "$before" ] &&
       curl --noproxy '*' -fsS --max-time 2 http://192.168.101.5:8080/health; then
        printf '\nService restarted. PID %s -> %s\n' "$before" "$after"
        exit 0
    fi
    sleep 1
done
exit 1
'@ | Out-Null
Save-Evidence '11-kernel-request-trace' Server1 'sudo lab-notes-trace' | Out-Null
$backup = Save-Evidence '12-backup-and-timer' Server1 'set -e; sudo systemctl start lab-notes-backup.service; systemctl is-enabled lab-notes-backup.timer; systemctl list-timers --all lab-notes-backup.timer --no-pager; sudo journalctl -u lab-notes-backup.service -n 35 -o cat --no-pager'
$published = [regex]::Matches(($backup -join "`n"), 'Published (notes-[0-9]{8}T[0-9]{15}Z\.sqlite)')
if ($published.Count -eq 0) { throw 'No published snapshot was found in the backup journal.' }
$snapshot = $published[$published.Count - 1].Groups[1].Value
Save-Evidence '13-server2-snapshot' Server2 "sudo ls -l /srv/lab-backup/snapshots/$snapshot /srv/lab-backup/snapshots/$snapshot.sha256" | Out-Null
$restored = Save-Evidence '14-restore-rehearsal' Server1 "sudo lab-notes-restore $snapshot"
if (($restored -join "`n") -notmatch 'Kernel trace evidence') { throw 'The restored application did not return the known test note.' }

$before = (Run-Guest Router 'cat /proc/sys/kernel/random/boot_id').Trim()
Run-Guest Router 'sudo systemd-run --quiet --on-active=3s /usr/bin/systemctl reboot' | Out-Null
$deadline = [DateTime]::UtcNow.AddMinutes(5)
$after = $before
do {
    Start-Sleep -Seconds 4
    try { $after = (Run-Guest Router 'cat /proc/sys/kernel/random/boot_id').Trim() } catch { continue }
} until ($after -ne $before -or [DateTime]::UtcNow -ge $deadline)
if ($after -eq $before) { throw 'Router reboot could not be confirmed.' }
@("boot_id_before=$before", "boot_id_after=$after") | Set-Content -LiteralPath (Join-Path $evidence '15-router-reboot.txt')
Save-Evidence '16-rules-after-reboot' Router 'set -e; systemctl is-enabled nftables; systemctl is-active nftables; sysctl net.ipv4.ip_forward; sudo nft list ruleset' | Out-Null
Save-Evidence '17-client1-after-reboot' Client1 'lab-smoke' | Out-Null
Save-Evidence '18-firewall-drop-after-reboot' Router "sudo journalctl -k -b --no-pager | grep 'LAB forward drop:'" | Out-Null
Write-Host "Evidence saved to $evidence"
if ($IncludeWindows -and -not $Client2PasswordFile) { Write-Host 'Copy both Client2 transcripts from Documents\Lab-A-evidence into the evidence directory.' }
