$ErrorActionPreference = 'Stop'
$ProgressPreference = 'SilentlyContinue'
$state = Join-Path $env:LOCALAPPDATA 'BMU024Backup'
$volume = Get-Volume -FileSystemLabel BMU024WIN
if ($volume.FileSystem -ne 'NTFS' -or -not $volume.DriveLetter) {
    throw 'The Windows iSCSI volume is unavailable.'
}
$root = "$($volume.DriveLetter):\"
$archive = Join-Path $state ('archive-' + [guid]::NewGuid() + '.zip')
$stdout = "$archive.stdout"
$stderr = "$archive.stderr"
try {
    Add-Type -AssemblyName System.IO.Compression.FileSystem
    $zip = [IO.Compression.ZipFile]::Open($archive, 'Create')
    try {
        $entries = [Collections.Generic.Queue[IO.FileSystemInfo]]::new()
        foreach ($entry in (Get-ChildItem -LiteralPath $root -Force)) {
            if ($entry.Name -notin @('System Volume Information', '$RECYCLE.BIN')) {
                $entries.Enqueue($entry)
            }
        }
        while ($entries.Count) {
            $entry = $entries.Dequeue()
            if ($entry.Attributes -band [IO.FileAttributes]::ReparsePoint) {
                throw "Unexpected reparse point on backup volume: $($entry.FullName)"
            }
            $relative = $entry.FullName.Substring($root.Length).Replace('\', '/')
            if ($entry.PSIsContainer) {
                $zip.CreateEntry("$relative/") | Out-Null
                foreach ($child in (Get-ChildItem -LiteralPath $entry.FullName -Force)) {
                    $entries.Enqueue($child)
                }
            } else {
                [IO.Compression.ZipFileExtensions]::CreateEntryFromFile($zip, $entry.FullName, $relative) | Out-Null
            }
        }
    } finally {
        $zip.Dispose()
    }
    $ssh = Join-Path $env:SystemRoot 'System32\OpenSSH\ssh.exe'
    $knownHosts = Join-Path $state 'known_hosts'
    $key = Join-Path $state 'id_ed25519'
    $arguments = '-T -o BatchMode=yes -o ConnectTimeout=10 -o StrictHostKeyChecking=yes ' +
        "-o UserKnownHostsFile=`"$knownHosts`" -i `"$key`" bmu024-winbackup@192.168.101.6 upload"
    $process = Start-Process -FilePath $ssh -ArgumentList $arguments -NoNewWindow -Wait -PassThru `
        -RedirectStandardInput $archive -RedirectStandardOutput $stdout -RedirectStandardError $stderr
    if ($process.ExitCode) { throw (Get-Content -Raw $stderr) }
    Get-Content $stdout
    $proof = Join-Path $root 'bmu024-proof.txt'
    if (Test-Path -LiteralPath $proof -PathType Leaf) {
        Get-FileHash -LiteralPath $proof | Select-Object -ExpandProperty Hash
    }
} finally {
    Remove-Item -LiteralPath $archive,$stdout,$stderr -ErrorAction SilentlyContinue
}
