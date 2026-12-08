#Requires -Version 7.2
[CmdletBinding(DefaultParameterSetName='Full')]
param(
    [Parameter(Mandatory, ParameterSetName='Full')]
    [string]$WindowsIso,
    [Parameter(Mandatory, ParameterSetName='Linux')]
    [switch]$LinuxOnly,
    [string]$StatePath = (Join-Path $PSScriptRoot 'state'),
    [string]$UbuntuVmdk,
    [string]$Prefix = 'LabA',
    [ValidateRange(1024,65535)][int]$SshPort = 2225,
    [switch]$Start,
    [switch]$IscsiProject
)
$ErrorActionPreference = 'Stop'
$PSNativeCommandUseErrorActionPreference = $false
. (Join-Path $PSScriptRoot 'New-LabIso.ps1')

if ($Prefix -notmatch '^[A-Za-z][A-Za-z0-9-]{0,23}$') { throw 'Invalid VM name prefix.' }
$vbox = (Get-Command VBoxManage.exe -ErrorAction SilentlyContinue).Source
if (-not $vbox) { $vbox = Join-Path $env:ProgramFiles 'Oracle/VirtualBox/VBoxManage.exe' }
if (-not (Test-Path -LiteralPath $vbox)) { throw 'Oracle VirtualBox 7.2 x64 is required. Install it on the host before building.' }
if ($WindowsIso) { $WindowsIso = (Resolve-Path -LiteralPath $WindowsIso).Path }
if ($UbuntuVmdk) { $UbuntuVmdk = (Resolve-Path -LiteralPath $UbuntuVmdk).Path }
$routerRules = 'router/nftables.conf'
if ($IscsiProject) {
    $routerRules = '../A4-iSCSI/nftables.conf'
    if (-not (Test-Path -LiteralPath (Join-Path $PSScriptRoot $routerRules) -PathType Leaf)) {
        throw 'Extract the A4-iSCSI and Lab-A folders side by side before building this project.'
    }
}
$StatePath = [IO.Path]::GetFullPath($StatePath)
if ($StatePath -match '[%"]') { throw 'StatePath must have no percent signs or double quotes for the SSH configuration.' }
if (Test-Path -LiteralPath $StatePath) { throw "Choose a fresh state directory. $StatePath already exists." }

function VBox {
    & $vbox @args
    if ($LASTEXITCODE) { throw "VBoxManage $($args[0]) failed with exit code $LASTEXITCODE." }
}
function Save-Text($Path, $Value) {
    [IO.File]::WriteAllText($Path, ($Value -replace "`r`n", "`n"), [Text.UTF8Encoding]::new($false))
}
function New-Key($Path) {
    $oldMode = $PSNativeCommandArgumentPassing
    try {
        $PSNativeCommandArgumentPassing = 'Standard'
        & ssh-keygen.exe -q -t ed25519 -N '' -f $Path
        if ($LASTEXITCODE) { throw 'ssh-keygen failed.' }
    } finally {
        $PSNativeCommandArgumentPassing = $oldMode
    }
}
function File-ForGuest($Path, $Source, $Mode = '0644') {
    @{
        path = $Path
        permissions = $Mode
        content = (Get-Content -LiteralPath (Join-Path $PSScriptRoot $Source) -Raw) -replace "`r`n", "`n"
    }
}
function Get-LabMac {
    $random = [Security.Cryptography.RandomNumberGenerator]::GetBytes(5)
    '02' + [Convert]::ToHexString($random)
}
function Write-LinuxSeed($NodeName, $Nics, $GuestFiles, $Commands, $Iso) {
    $seed = Join-Path $StatePath "seed-$NodeName"
    New-Item -ItemType Directory $seed | Out-Null
    $devices = [ordered]@{}
    foreach ($nic in $Nics) {
        $entry = [ordered]@{
            match = @{'macaddress' = (($nic.Mac -replace '(..)(?!$)', '$1:').ToLowerInvariant())}
            'set-name' = $nic.Name
            dhcp4 = [bool]$nic.Dhcp
            dhcp6 = $false
            'link-local' = @()
        }
        if ($nic.Address) { $entry.addresses = @($nic.Address) }
        if ($nic.Gateway) { $entry.routes = @(@{to='default'; via=$nic.Gateway}) }
        if ($nic.Dhcp) { $entry['dhcp4-overrides'] = @{'use-dns'=$false} }
        if ($nic.Dhcp -or $nic.Gateway) { $entry.nameservers = @{addresses=@('10.0.2.3','1.1.1.1')} }
        $devices[$nic.Name] = $entry
    }
    $config = [ordered]@{
        hostname = $NodeName.ToLowerInvariant()
        manage_etc_hosts = $true
        timezone = 'Europe/Istanbul'
        ssh_pwauth = $false
        disable_root = $true
        ssh_deletekeys = $true
        ssh_keys = @{
            ed25519_private = (Get-Content -LiteralPath $hostKeys[$NodeName] -Raw)
            ed25519_public = (Get-Content -LiteralPath ($hostKeys[$NodeName]+'.pub') -Raw).Trim()
        }
        users = @(@{
            name = 'labadmin'; groups = @('sudo'); shell = '/bin/bash'
            lock_passwd = $true; sudo = 'ALL=(ALL) NOPASSWD:ALL'
            ssh_authorized_keys = @($adminPublic)
        })
        write_files = @($GuestFiles)
        runcmd = ,@('/bin/bash','-euxc', (($Commands.TrimEnd() + "`ntouch /var/lib/lab-a-provisioned") -replace "`r`n", "`n"))
    }
    Save-Text (Join-Path $seed 'meta-data') "instance-id: $Prefix-$NodeName`nlocal-hostname: $($NodeName.ToLowerInvariant())`n"
    Save-Text (Join-Path $seed 'network-config') (@{version=2;ethernets=$devices} | ConvertTo-Json -Depth 12)
    Save-Text (Join-Path $seed 'user-data') ("#cloud-config`n" + ($config | ConvertTo-Json -Depth 12))
    New-LabIso -Source $seed -Destination $Iso -Label CIDATA
}
function New-Machine($Role, $Os, $Memory, $Cpus, $Video, $Nics) {
    $name = "$Prefix-$Role"
    VBox createvm --name=$name --platform-architecture=x86 --ostype=$Os --basefolder=$StatePath --register
    VBox modifyvm $name --memory=$Memory --cpus=$Cpus --vram=$Video --ioapic=on
    VBox storagectl $name --name SATA --add sata --controller IntelAhci --portcount 4
    for ($index = 0; $index -lt $Nics.Count; $index++) {
        $number = $index + 1
        $nic = $Nics[$index]
        $type = if ($nic.Dhcp) { 'nat' } else { 'intnet' }
        VBox modifyvm $name "--nic${number}=$type" "--mac-address${number}=$($nic.Mac)" "--nic-type${number}=82540EM" "--cable-connected${number}=on"
        if ($nic.Network) { VBox modifyvm $name "--intnet${number}=$Prefix-$($nic.Network)" }
    }
}
function Add-Disk($Name, $Path, $Port, $Type) {
    VBox storageattach $Name --storagectl SATA --port=$Port --device=0 --type=$Type --medium=$Path
}

$roles = @('Router','Server1','Server2','Client1')
$allRoles = $roles + @('Client2' | Where-Object { -not $LinuxOnly })
$existing = @(VBox list vms)
foreach ($role in $allRoles) {
    if ($existing -match ('^"' + [regex]::Escape("$Prefix-$role") + '" ')) {
        throw "VM $Prefix-$role already exists. Choose an unused -Prefix."
    }
}
New-Item -ItemType Directory $StatePath | Out-Null
$keys = Join-Path $StatePath 'keys'
New-Item -ItemType Directory $keys | Out-Null
if (-not $UbuntuVmdk) {
    $origin = 'https://cloud-images.ubuntu.com/releases/noble/release'
    $imageName = 'ubuntu-24.04-server-cloudimg-amd64.vmdk'
    $UbuntuVmdk = Join-Path $StatePath $imageName
    $sums = (Invoke-WebRequest "$origin/SHA256SUMS").Content
    if ($sums -is [byte[]]) { $sums = [Text.Encoding]::ASCII.GetString($sums) }
    $expected = [regex]::Match($sums, ('(?m)^([a-fA-F0-9]{64}) +\*?' + [regex]::Escape($imageName) + '\r?$')).Groups[1].Value
    if (-not $expected) { throw 'The Canonical checksum for the VMDK is missing.' }
    Write-Host 'Downloading the Ubuntu 24.04 server image.'
    Invoke-WebRequest "$origin/$imageName" -OutFile $UbuntuVmdk
    if ((Get-FileHash -LiteralPath $UbuntuVmdk -Algorithm SHA256).Hash -ne $expected) {
        throw 'The Ubuntu image hash does not match the published checksum.'
    }
} else {
    $localVmdk = Join-Path $StatePath 'ubuntu-source.vmdk'
    Copy-Item -LiteralPath $UbuntuVmdk -Destination $localVmdk
    $UbuntuVmdk = $localVmdk
}

# Convert once so repeated clones use a VDI with a persistent medium UUID.
$ubuntuBase = Join-Path $StatePath 'Ubuntu-base.vdi'
VBox clonemedium disk $UbuntuVmdk $ubuntuBase --format VDI

$adminKey = Join-Path $keys 'admin'
$backupKey = Join-Path $keys 'backup'
New-Key $adminKey
New-Key $backupKey
$adminPublic = (Get-Content -LiteralPath "$adminKey.pub" -Raw).Trim()
$backupPublic = (Get-Content -LiteralPath "$backupKey.pub" -Raw).Trim()
$hostKeys = @{}
foreach ($role in $roles) {
    $hostKeys[$role] = Join-Path $keys "host-$role"
    New-Key $hostKeys[$role]
}

$plan = @{
    Router = @(
        @{Name='lan1'; Network='LAN1'; Address='192.168.101.251/24'}
        @{Name='lan2'; Network='LAN2'; Address='192.168.102.251/24'}
        @{Name='wan'; Dhcp=$true}
    )
    Server1 = @(@{Name='lan'; Network='LAN1'; Address='192.168.101.5/24'; Gateway='192.168.101.251'})
    Server2 = @(@{Name='lan'; Network='LAN1'; Address='192.168.101.6/24'; Gateway='192.168.101.251'})
    Client1 = @(@{Name='lan'; Network='LAN2'; Address='192.168.102.5/24'; Gateway='192.168.102.251'})
    Client2 = @(@{Name='lan'; Network='LAN2'; Address='192.168.102.6/24'; Gateway='192.168.102.251'})
}
foreach ($role in $allRoles) {
    foreach ($nic in $plan[$role]) { $nic.Mac = Get-LabMac }
}
$guestFiles = @{
    Router = @(
        (File-ForGuest '/etc/nftables.conf' $routerRules)
        (File-ForGuest '/usr/local/sbin/lab-refresh-windows-ca' 'router/refresh-windows-ca.sh' '0755')
        (File-ForGuest '/etc/systemd/system/lab-windows-ca.service' 'router/lab-windows-ca.service')
        (File-ForGuest '/etc/systemd/system/lab-windows-ca.timer' 'router/lab-windows-ca.timer')
        (File-ForGuest '/etc/sysctl.d/99-lab-a.conf' 'router/99-lab-a.conf')
        (File-ForGuest '/usr/local/sbin/lab-netem' 'router/netem.sh' '0755')
    )
    Server1 = @(
        (File-ForGuest '/opt/lab-a/notes.py' 'server1/notes.py')
        (File-ForGuest '/etc/systemd/system/lab-notes.service' 'server1/lab-notes.service')
        (File-ForGuest '/etc/systemd/system/lab-notes-backup.service' 'server1/lab-notes-backup.service')
        (File-ForGuest '/etc/systemd/system/lab-notes-backup.timer' 'server1/lab-notes-backup.timer')
        (File-ForGuest '/usr/local/sbin/lab-notes-backup' 'server1/backup.sh' '0755')
        (File-ForGuest '/usr/local/sbin/lab-notes-restore' 'server1/restore.sh' '0755')
        (File-ForGuest '/usr/local/sbin/lab-notes-trace' 'server1/trace.sh' '0755')
        (File-ForGuest '/etc/lab-a/backup-ssh.conf' 'server1/backup-ssh.conf')
        @{path='/etc/lab-a/backup-key';permissions='0400';content=(Get-Content -LiteralPath $backupKey -Raw)}
        @{path='/etc/lab-a/backup-known-hosts';permissions='0644';content=("192.168.101.6 " + (Get-Content -LiteralPath ($hostKeys.Server2+'.pub') -Raw))}
    )
    Server2 = @(
        (File-ForGuest '/etc/ssh/sshd_config.d/99-lab-backup.conf' 'server2/10-lab-backup.conf')
        @{path='/root/lab-backup-authorized-key';permissions='0600';content="restrict,from=`"192.168.101.5`" $backupPublic`n"}
    )
    Client1 = @(
        (File-ForGuest '/usr/local/bin/lab-smoke' 'client1/smoke.sh' '0755')
        (File-ForGuest '/usr/local/bin/lab-measure' 'client1/measure.sh' '0755')
    )
}
$commands = @{
    Router = @'
nft -c -f /etc/nftables.conf
systemctl enable --now nftables
nft -f /etc/nftables.conf
sysctl -p /etc/sysctl.d/99-lab-a.conf
systemctl daemon-reload
systemctl enable --now lab-windows-ca.timer
if ! modprobe sch_netem; then
    sed -i 's@http://@https://@g' /etc/apt/sources.list.d/ubuntu.sources
    apt-get -o Acquire::Retries=3 update
    apt-get -o Acquire::Retries=3 install -y "linux-modules-extra-$(uname -r)"
    modprobe sch_netem
fi
'@
    Server1 = @'
useradd --system --user-group --shell /usr/sbin/nologin lab-notes
chown lab-notes:lab-notes /etc/lab-a/backup-key
systemctl daemon-reload
systemctl enable --now lab-notes.service lab-notes-backup.timer
'@
    Server2 = @'
useradd --system --user-group --create-home --home-dir /var/lib/lab-backup --shell /usr/sbin/nologin lab-backup
install -d -m 0755 -o root -g root /srv/lab-backup
install -d -m 0700 -o lab-backup -g lab-backup /srv/lab-backup/snapshots /var/lib/lab-backup/.ssh
install -m 0600 -o lab-backup -g lab-backup /root/lab-backup-authorized-key /var/lib/lab-backup/.ssh/authorized_keys
rm /root/lab-backup-authorized-key
install -d -m 0755 /run/sshd
sshd -t
systemctl reload-or-restart ssh.service
'@
    Client1 = 'command -v curl; command -v ping'
}
if ($IscsiProject) {
    foreach ($role in 'Server1', 'Server2', 'Client1') {
        $guestFiles[$role] = @()
        $commands[$role] = 'command -v ssh'
    }
}
foreach ($role in $roles) {
    $name = "$Prefix-$role"
    $seedIso = Join-Path $StatePath "$role-seed.iso"
    Write-LinuxSeed $role $plan[$role] $guestFiles[$role] $commands[$role] $seedIso
    $memory = if ($role -eq 'Router') { 1024 } else { 768 }
    New-Machine $role Ubuntu_64 $memory 1 16 $plan[$role]
    VBox modifyvm $name --firmware bios --graphicscontroller vmsvga --boot1 disk --boot2 none
    if ($role -eq 'Router') {
        VBox modifyvm $name --nat-net3 '10.0.2.0/24' --nat-pf3 "lab-ssh,tcp,127.0.0.1,$SshPort,,22"
    }
    $disk = Join-Path $StatePath "$role.vdi"
    VBox clonemedium disk $ubuntuBase $disk --format VDI
    VBox modifymedium disk $disk --resize 12288
    Add-Disk $name $disk 0 hdd
    Add-Disk $name $seedIso 1 dvddrive
}
if (-not $LinuxOnly) {
    $name = "$Prefix-Client2"
    New-Machine 'Client2' Windows11_64 4096 3 128 $plan.Client2
    VBox modifyvm $name --firmware efi64 --graphicscontroller vboxsvga --tpm-type 2.0 --boot1 dvd --boot2 disk
    VBox modifynvram $name inituefivarstore
    VBox modifynvram $name enrollmssignatures
    VBox modifynvram $name enrollorclpk
    VBox modifynvram $name secureboot --enable
    $disk = Join-Path $StatePath 'Client2.vdi'
    VBox createmedium disk --filename=$disk --size=65536 --format=VDI
    Add-Disk $name $disk 0 hdd
    Add-Disk $name $WindowsIso 1 dvddrive
    $clientTools = Join-Path $StatePath 'Client2-tools.iso'
    $clientToolsSource = Join-Path $PSScriptRoot 'client2'
    if ($IscsiProject) {
        $projectTools = New-Item -ItemType Directory -Path (Join-Path $StatePath 'client2-tools')
        Copy-Item -LiteralPath (Join-Path $clientToolsSource 'Configure-Client2.ps1') -Destination $projectTools.FullName
        foreach ($file in 'client2.ps1', 'backup-windows.ps1', 'register-windows-backup.ps1') {
            Copy-Item -LiteralPath (Join-Path $PSScriptRoot "../A4-iSCSI/$file") -Destination $projectTools.FullName
        }
        $clientToolsSource = $projectTools.FullName
    }
    New-LabIso -Source $clientToolsSource -Destination $clientTools -Label LABFILES
    Add-Disk $name $clientTools 2 dvddrive
}

$knownHosts = foreach ($role in $roles) {
    "lab-a-$($role.ToLowerInvariant()) " + (Get-Content -LiteralPath ($hostKeys[$role]+'.pub') -Raw).Trim()
}
Save-Text (Join-Path $StatePath 'known_hosts') (($knownHosts -join "`n") + "`n")
$sshBlocks = @(
    "Host Router`n    HostName 127.0.0.1`n    Port $SshPort`n    HostKeyAlias lab-a-Router"
    "Host Server1`n    HostName 192.168.101.5`n    HostKeyAlias lab-a-Server1`n    ProxyJump Router"
    "Host Server2`n    HostName 192.168.101.6`n    HostKeyAlias lab-a-Server2`n    ProxyJump Router"
    "Host Client1`n    HostName 192.168.102.5`n    HostKeyAlias lab-a-Client1`n    ProxyJump Router"
    "Host *`n    User labadmin`n    IdentityFile `"$($adminKey.Replace('\','/'))`"`n    UserKnownHostsFile `"$($StatePath.Replace('\','/'))/known_hosts`"`n    StrictHostKeyChecking yes`n    IdentitiesOnly yes`n    BatchMode yes`n    ConnectTimeout 10`n    ServerAliveInterval 15`n    ServerAliveCountMax 4"
)
Save-Text (Join-Path $StatePath 'ssh_config') (($sshBlocks -join "`n") + "`n")
if ($Start) {
    foreach ($role in $roles) { VBox startvm "$Prefix-$role" --type headless }
    if (-not $LinuxOnly) { VBox startvm "$Prefix-Client2" --type gui }
}
Write-Host "Lab VM configuration and SSH access saved to $StatePath"
