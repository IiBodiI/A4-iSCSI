param(
    [Parameter(Mandatory)]
    [ValidateSet('baseline', 'impaired')]
    [string]$Profile
)
$ErrorActionPreference = 'Stop'
$address = '192.168.101.5'
$base = "http://${address}:8080"
$stamp = Get-Date -Format 'yyyyMMdd-HHmmss-fff'
$folder = Join-Path ([Environment]::GetFolderPath('MyDocuments')) 'Lab-A-evidence'
New-Item -ItemType Directory -Force $folder | Out-Null
$file = Join-Path $folder "Client2-$Profile-$stamp.txt"
Start-Transcript -LiteralPath $file | Out-Null
try {
    "Client2 profile=$Profile timestamp=$(Get-Date -Format o)"
    & ipconfig.exe
    if ($Profile -eq 'baseline') {
        & curl.exe --noproxy '*' -fsS --max-time 15 "$base/health"
        if ($LASTEXITCODE) { throw 'GET /health failed.' }
        $marker = "Client2-$stamp"
        $json = @{text = $marker} | ConvertTo-Json -Compress
        $json | & curl.exe --noproxy '*' -fsS --max-time 15 -H 'Content-Type: application/json' --data-binary '@-' "$base/notes"
        if ($LASTEXITCODE) { throw 'POST /notes failed.' }
        $notes = & curl.exe --noproxy '*' -fsS --max-time 15 "$base/notes"
        if ($LASTEXITCODE -or $notes -notmatch [regex]::Escape($marker)) { throw 'GET /notes did not return the Windows test note.' }
        $notes
        $socket = [Net.Sockets.TcpClient]::new()
        try {
            $probe = $socket.BeginConnect('192.168.101.6', 22, $null, $null)
            if ($probe.AsyncWaitHandle.WaitOne(4000)) {
                $socket.EndConnect($probe)
                throw 'Cross-LAN SSH unexpectedly succeeded.'
            }
        } finally {
            $socket.Dispose()
        }
        'PASS: Client2 to Server2 TCP/22 blocked'
        $https = & curl.exe -4 -fsSI --noproxy '*' --connect-timeout 55 --max-time 65 -o NUL -w 'http=%{http_code} certificate_verify=%{ssl_verify_result} seconds=%{time_total}\n' https://ubuntu.com/
        if ($LASTEXITCODE -ne 0 -or $https -notmatch '^http=200 certificate_verify=0 ') {
            throw 'Ubuntu Internet HTTPS check failed.'
        }
        "PASS: Client2 Internet HTTPS $https"
    }
    & ping.exe -n 30 -w 2000 $address
    $completed = 0
    foreach ($run in 1..3) {
        $result = & curl.exe --noproxy '*' -fsS --max-time 180 -o NUL -w '%{http_code} %{size_download} %{time_total} %{speed_download}' "$base/payload"
        if ($LASTEXITCODE -eq 0) {
            $code, $bytes, $seconds, $bytesPerSecond = $result -split ' '
            $mbps = [double]::Parse($bytesPerSecond, [Globalization.CultureInfo]::InvariantCulture) * 8 / 1e6
            'run={0} http={1} bytes={2} seconds={3} bytes_per_sec={4} Mbps={5:F3}' -f $run,$code,$bytes,$seconds,$bytesPerSecond,$mbps
            if ($code -eq '200' -and $bytes -eq '16777216') { $completed++ }
        } else {
            "run=$run status=failed metrics=$result"
        }
    }
    if ($completed -eq 0 -or ($Profile -eq 'baseline' -and $completed -ne 3)) {
        throw "Only $completed complete payload transfers were recorded."
    }
} finally {
    Stop-Transcript | Out-Null
    "Evidence saved to $file"
}
