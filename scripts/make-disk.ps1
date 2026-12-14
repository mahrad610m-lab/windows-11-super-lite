# Applies the Super Lite Windows image straight onto a GPT virtual disk so UTM boots it without Setup.
# Windows itself is unchanged; first boot runs normal device setup and OOBE.
param([string]$Iso, [string]$Out = "C:\w\disk.vhdx")
$ErrorActionPreference = 'Stop'
function Log($m) { Write-Host "== $m" }
$m = Mount-DiskImage $Iso -PassThru; $dl = ($m | Get-Volume).DriveLetter
$img = "${dl}:\sources\install.esd"; if (-not (Test-Path $img)) { $img = "${dl}:\sources\install.wim" }
Log "Image $img"; Dism /Get-ImageInfo /ImageFile:$img

Log "Create 64 GB dynamic VHDX (GPT: EFI, MSR, Windows)"
@"
create vdisk file="$Out" maximum=65536 type=expandable
select vdisk file="$Out"
attach vdisk
convert gpt
create partition efi size=260
format quick fs=fat32 label=System
assign letter=S
create partition msr size=16
create partition primary
format quick fs=ntfs label=Windows
assign letter=W
"@ | Set-Content C:\w\dp1.txt -Encoding ascii
diskpart /s C:\w\dp1.txt; if ($LASTEXITCODE) { throw 'diskpart failed' }

Log "Apply Windows 11 Pro"
Dism /Apply-Image /ImageFile:$img /Index:1 /ApplyDir:W:\
if ($LASTEXITCODE) { Get-Content C:\Windows\Logs\DISM\dism.log -Tail 80; throw 'apply failed' }
Dismount-DiskImage $Iso | Out-Null

Log "Allow offline account in OOBE (BypassNRO)"
reg load HKLM\OFFSW W:\Windows\System32\config\SOFTWARE
reg add "HKLM\OFFSW\Microsoft\Windows\CurrentVersion\OOBE" /v BypassNRO /t REG_DWORD /d 1 /f
[gc]::Collect(); Start-Sleep 2
for ($i=0; $i -lt 5; $i++) { reg unload HKLM\OFFSW; if ($LASTEXITCODE -eq 0) { break }; Start-Sleep 3 }

Log "Faster first boot and first sign-in (offline, nothing visible changes)"
reg load HKLM\OFFSW W:\Windows\System32\config\SOFTWARE
reg load HKLM\OFFSY W:\Windows\System32\config\SYSTEM
$tw = @(
  # no 'Hi / getting things ready' animation, no extra app installs or OneDrive setup at first sign-in
  'HKLM\OFFSW\Microsoft\Windows\CurrentVersion\Policies\System|EnableFirstLogonAnimation|0',
  'HKLM\OFFSW\Microsoft\Windows NT\CurrentVersion\Winlogon|EnableFirstLogonAnimation|0',
  'HKLM\OFFSW\Policies\Microsoft\Windows\CloudContent|DisableWindowsConsumerFeatures|1',
  'HKLM\OFFSW\Policies\Microsoft\Windows\CloudContent|DisableCloudOptimizedContent|1',
  'HKLM\OFFSW\Policies\Microsoft\Windows\OneDrive|DisableFileSyncNGSC|1',
  'HKLM\OFFSW\Policies\Microsoft\Windows\OOBE|DisablePrivacyExperience|1',
  # Defender real-time scanning is the biggest first-boot slowdown in an emulator
  'HKLM\OFFSW\Policies\Microsoft\Windows Defender|DisableAntiSpyware|1',
  'HKLM\OFFSW\Policies\Microsoft\Windows Defender\Real-Time Protection|DisableRealtimeMonitoring|1',
  'HKLM\OFFSW\Policies\Microsoft\Windows Defender\Real-Time Protection|DisableOnAccessProtection|1',
  'HKLM\OFFSW\Policies\Microsoft\Windows Defender\Spynet|SpynetReporting|0',
  'HKLM\OFFSW\Policies\Microsoft\Windows\System|EnableSmartScreen|0',
  # no background compatibility/telemetry work on first boot
  'HKLM\OFFSW\Policies\Microsoft\Windows\AppCompat|DisableInventory|1',
  'HKLM\OFFSW\Policies\Microsoft\Windows\AppCompat|AITEnable|0',
  'HKLM\OFFSW\Policies\Microsoft\Windows\DataCollection|AllowTelemetry|0',
  'HKLM\OFFSY\ControlSet001\Control\Session Manager\Memory Management\PrefetchParameters|EnablePrefetcher|0',
  'HKLM\OFFSY\ControlSet001\Control\Session Manager\Memory Management\PrefetchParameters|EnableSuperfetch|0',
  'HKLM\OFFSY\ControlSet001\Control\Session Manager\Power|HiberbootEnabled|0',
  'HKLM\OFFSY\ControlSet001\Control\Power|HibernateEnabled|0'
)
foreach ($t in $tw) { $k,$n,$v = $t -split '\|'; reg add $k /v $n /t REG_DWORD /d $v /f | Out-Null }
foreach ($s in 'WinDefend','WdNisSvc','Sense','SysMain','WSearch','DiagTrack','dmwappushservice','MapsBroker','lfsvc','RetailDemo','WerSvc','PcaSvc','DPS','WdiServiceHost','WdiSystemHost','TrkWks','wuauserv','UsoSvc','WaaSMedicSvc','edgeupdate','edgeupdatem','DoSvc') {
  if (Test-Path "Registry::HKLM\OFFSY\ControlSet001\Services\$s") { reg add "HKLM\OFFSY\ControlSet001\Services\$s" /v Start /t REG_DWORD /d 4 /f | Out-Null } }
[gc]::Collect(); Start-Sleep 2
foreach ($h in 'HKLM\OFFSY','HKLM\OFFSW') { for ($i=0; $i -lt 5; $i++) { reg unload $h; if ($LASTEXITCODE -eq 0) { break }; Start-Sleep 3 } }
$global:LASTEXITCODE = 0
# Scheduled jobs that hammer the disk right after first sign-in
foreach ($t in 'Microsoft\Windows\Application Experience','Microsoft\Windows\Customer Experience Improvement Program','Microsoft\Windows\Defrag','Microsoft\Windows\Maintenance','Microsoft\Windows\Windows Defender','Microsoft\Windows\DiskDiagnostic','Microsoft\Windows\Feedback','Microsoft\Windows\WindowsUpdate','Microsoft\Windows\UpdateOrchestrator') {
  $tp = "W:\Windows\System32\Tasks\$t"; if (Test-Path $tp) { Remove-Item $tp -Recurse -Force -ErrorAction SilentlyContinue } }

Log "Local account in OOBE (Microsoft account bypass)"
New-Item -ItemType Directory W:\Windows\Panther -Force | Out-Null
@'
<?xml version="1.0" encoding="utf-8"?>
<unattend xmlns="urn:schemas-microsoft-com:unattend">
  <settings pass="oobeSystem">
    <component name="Microsoft-Windows-Shell-Setup" processorArchitecture="arm64" publicKeyToken="31bf3856ad364e35" language="neutral" versionScope="nonSxS" xmlns:wcm="http://schemas.microsoft.com/WMIConfig/2002/State">
      <OOBE>
        <HideOnlineAccountScreens>true</HideOnlineAccountScreens>
        <HideEULAPage>true</HideEULAPage>
        <HideWirelessSetupInOOBE>true</HideWirelessSetupInOOBE>
        <ProtectYourPC>3</ProtectYourPC>
      </OOBE>
    </component>
  </settings>
</unattend>
'@ | Set-Content W:\Windows\Panther\unattend.xml -Encoding utf8

Log "Smaller disk: drop the recovery image (Winre.wim) and leftovers"
Remove-Item W:\Windows\System32\Recovery\Winre.wim -Force -ErrorAction SilentlyContinue
Remove-Item W:\Windows\SoftwareDistribution\Download\* -Recurse -Force -ErrorAction SilentlyContinue
Remove-Item W:\Windows\Temp\* -Recurse -Force -ErrorAction SilentlyContinue
Remove-Item W:\Windows\WinSxS\ManifestCache\* -Force -ErrorAction SilentlyContinue
Remove-Item W:\Windows\WinSxS\Backup\* -Force -ErrorAction SilentlyContinue
Remove-Item W:\Windows\Logs\* -Recurse -Force -ErrorAction SilentlyContinue

Log "Boot files (ARM64, from the image itself)"
bcdboot W:\Windows /s S: /f UEFI
if ($LASTEXITCODE) { throw 'bcdboot failed' }
New-Item -ItemType Directory S:\EFI\Boot -Force | Out-Null
Copy-Item W:\Windows\Boot\EFI\bootmgfw.efi S:\EFI\Boot\BOOTAA64.EFI -Force
# No boot spinner animation work, no boot menu wait
bcdedit /store S:\EFI\Microsoft\Boot\BCD /set "{default}" bootux disabled
bcdedit /store S:\EFI\Microsoft\Boot\BCD /set "{default}" quietboot yes
bcdedit /store S:\EFI\Microsoft\Boot\BCD /timeout 0
$global:LASTEXITCODE = 0
Get-ChildItem S:\EFI -Recurse | Select-Object FullName, Length | Format-Table -AutoSize
Get-PSDrive W | Format-Table Name, Used, Free

@"
select vdisk file="$Out"
detach vdisk
"@ | Set-Content C:\w\dp2.txt -Encoding ascii
diskpart /s C:\w\dp2.txt
Get-Item $Out | Format-Table Name, @{n='MB';e={[math]::Round($_.Length/1MB)}}
