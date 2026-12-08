#Requires -RunAsAdministrator
param([int]$InterfaceIndex)
$ErrorActionPreference = 'Stop'
if (-not $InterfaceIndex) {
    $candidates = @(Get-NetAdapter | Where-Object Status -eq Up)
    if ($candidates.Count -ne 1) {
        Get-NetAdapter | Format-Table Name, InterfaceIndex, MacAddress, Status
        throw 'Specify the LAN2 network adapter with -InterfaceIndex.'
    }
    $InterfaceIndex = $candidates[0].InterfaceIndex
}
$targetAddress = '192.168.102.6'
$gateway = '192.168.102.251'
Set-NetIPInterface -InterfaceIndex $InterfaceIndex -AddressFamily IPv4 -Dhcp Disabled
Get-NetIPAddress -InterfaceIndex $InterfaceIndex -AddressFamily IPv4 |
    Where-Object { $_.IPAddress -ne $targetAddress -or $_.PrefixLength -ne 24 } |
    Remove-NetIPAddress -Confirm:$false
if (-not (Get-NetIPAddress -InterfaceIndex $InterfaceIndex -IPAddress $targetAddress -ErrorAction SilentlyContinue)) {
    New-NetIPAddress -InterfaceIndex $InterfaceIndex -IPAddress $targetAddress -PrefixLength 24 | Out-Null
}
Get-NetRoute -InterfaceIndex $InterfaceIndex -AddressFamily IPv4 -DestinationPrefix '0.0.0.0/0' -ErrorAction SilentlyContinue |
    Where-Object NextHop -ne $gateway | Remove-NetRoute -Confirm:$false
if (-not (Get-NetRoute -InterfaceIndex $InterfaceIndex -DestinationPrefix '0.0.0.0/0' -NextHop $gateway -ErrorAction SilentlyContinue)) {
    New-NetRoute -InterfaceIndex $InterfaceIndex -DestinationPrefix '0.0.0.0/0' -NextHop $gateway | Out-Null
}
Set-DnsClientServerAddress -InterfaceIndex $InterfaceIndex -ServerAddresses '10.0.2.3','1.1.1.1'
Get-NetIPConfiguration -InterfaceIndex $InterfaceIndex
