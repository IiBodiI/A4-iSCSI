#Requires -Version 7.2
param(
    [Parameter(Mandatory)][string]$Iso,
    [string]$StatePath = (Join-Path $PSScriptRoot 'state'),
    [string]$Prefix = 'LabA'
)
$ErrorActionPreference = 'Stop'
$labSource = $PSScriptRoot
$vbox = 'C:/Program Files/Oracle/VirtualBox/VBoxManage.exe'
$media = (Resolve-Path -LiteralPath $Iso).Path
$state = (Resolve-Path -LiteralPath $StatePath).Path
$name = "$Prefix-Client2"

function VBox {
    & $vbox @args
    if ($LASTEXITCODE) { throw "VBoxManage $($args[0]) failed with $LASTEXITCODE." }
}

VBox unattended detect "--iso=$media"
VBox createvm --name=$name --platform-architecture=x86 --ostype=Windows11_64 --basefolder=$state --register
VBox modifyvm $name --memory=4096 --cpus=3 --vram=128 --ioapic=on --firmware=efi64 --graphicscontroller=vboxsvga --tpm-type=2.0 --boot1=dvd --boot2=disk
VBox modifyvm $name --nic1=intnet "--intnet1=$Prefix-LAN2" --nic-type1=82540EM --cable-connected1=on
VBox modifynvram $name inituefivarstore
VBox modifynvram $name enrollmssignatures
VBox modifynvram $name enrollorclpk
VBox modifynvram $name secureboot --enable
VBox storagectl $name --name SATA --add sata --controller IntelAhci --portcount 4
$disk = Join-Path $state 'Client2.vdi'
VBox createmedium disk --filename=$disk --size=65536 --format=VDI
VBox storageattach $name --storagectl SATA --port=0 --device=0 --type=hdd --medium=$disk
VBox storageattach $name --storagectl SATA --port=1 --device=0 --type=dvddrive --medium=emptydrive

$credentialFile = Join-Path $state 'client2-password'
$password = 'Lab!' + [Convert]::ToHexString([Security.Cryptography.RandomNumberGenerator]::GetBytes(18)) + 'k5'
[IO.File]::WriteAllText($credentialFile, $password, [Text.UTF8Encoding]::new($false))
$networkSetup = Get-Content -LiteralPath (Join-Path $labSource 'client2/Configure-Client2.ps1') -Raw
$encoded = [Convert]::ToBase64String([Text.Encoding]::Unicode.GetBytes($networkSetup))
$postInstall = "powershell.exe -NoProfile -ExecutionPolicy Bypass -EncodedCommand $encoded"
$unattended = @(
    'unattended', 'install', $name, "--iso=$media", '--user=labstudent',
    "--user-password-file=$credentialFile", "--admin-password-file=$credentialFile",
    '--install-additions', '--locale=en_US', '--country=US',
    '--hostname=client2.lab-a.test', "--post-install-command=$postInstall"
)
# Discard standard output because the unattended settings include guest credentials.
VBox @unattended --dry-run | Out-Null
VBox @unattended --start-vm=headless | Out-Null
Write-Host "$name started unattended."
