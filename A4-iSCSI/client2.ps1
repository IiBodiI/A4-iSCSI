#Requires -RunAsAdministrator
$ErrorActionPreference = 'Stop'
$portal = '192.168.101.6'
$target = 'iqn.2026-12.edu.beu:bmu024.windows'
$logDir = Join-Path $env:LOCALAPPDATA 'BMU024Backup'
New-Item -ItemType Directory -Path $logDir -Force | Out-Null
$log = Join-Path $logDir 'bmu024-windows.txt'
Start-Transcript -LiteralPath $log | Out-Null
try {
    Set-Service MSiSCSI -StartupType Automatic
    Start-Service MSiSCSI
    Get-InitiatorPort | Format-List NodeAddress, ConnectionType
    if (-not (Get-IscsiTargetPortal | Where-Object TargetPortalAddress -eq $portal)) {
        New-IscsiTargetPortal -TargetPortalAddress $portal | Out-Null
    }
    $sessions = @(Get-IscsiSession | Where-Object { $_.TargetNodeAddress -eq $target -and $_.IsConnected })
    if ($sessions.Count -eq 0) {
        Connect-IscsiTarget -NodeAddress $target -TargetPortalAddress $portal -IsPersistent $true | Out-Null
    } elseif ($sessions.Count -eq 1 -and -not $sessions[0].IsPersistent) {
        Register-IscsiSession -SessionIdentifier $sessions[0].SessionIdentifier | Out-Null
    }
    $session = @(Get-IscsiSession | Where-Object {
        $_.TargetNodeAddress -eq $target -and $_.IsConnected -and $_.IsPersistent
    })
    if ($session.Count -ne 1) { throw 'Expected a single persistent BMU024 Windows iSCSI session.' }
    $session | Format-List TargetNodeAddress, InitiatorNodeAddress, IsConnected, IsPersistent
    $disks = @(Get-Disk -iSCSISession $session[0] | Where-Object { $_.BusType -eq 'iSCSI' -and $_.Size -eq 128MB })
    if ($disks.Count -ne 1) { throw 'Expected exactly one 128 MiB iSCSI disk for BMU024.' }
    $disk = $disks[0]
    Set-Disk -Number $disk.Number -IsOffline $false
    Set-Disk -Number $disk.Number -IsReadOnly $false
    if ($disk.PartitionStyle -eq 'RAW') {
        Initialize-Disk -Number $disk.Number -PartitionStyle MBR
        New-Partition -DiskNumber $disk.Number -UseMaximumSize -AssignDriveLetter |
            Format-Volume -FileSystem NTFS -NewFileSystemLabel BMU024WIN -Confirm:$false | Out-Null
    }
    $volume = Get-Volume -FileSystemLabel BMU024WIN
    $letter = $volume.DriveLetter
    if (-not $letter -or (Get-Partition -DriveLetter $letter).DiskNumber -ne $disk.Number) {
        throw 'The expected Windows test volume could not be verified.'
    }
    $message = 'BMU024 Client2 iSCSI test'
    $file = "${letter}:\bmu024-proof.txt"
    if (-not (Test-Path -LiteralPath $file)) {
        Set-Content -LiteralPath $file -Value $message -Encoding ASCII
    }
    if ((Get-Content -LiteralPath $file -Raw).Trim() -ne $message) { throw 'iSCSI file read-back mismatch.' }
    Get-Disk -Number $disk.Number | Format-List Number, BusType, Size
    Get-Volume -DriveLetter $letter | Format-List DriveLetter, FileSystem, FileSystemLabel
    Get-FileHash -LiteralPath $file
    'PASS Windows iSCSI read/write'
} finally {
    Stop-Transcript | Out-Null
}
