# Applies the Super Lite Windows image straight onto a GPT virtual disk so UTM boots it without Setup.
# Windows itself is unchanged; first boot runs normal device setup and OOBE.
param([string]$Iso, [string]$Out = "C:\w\disk.vhdx", [string]$Arch = "ARM64", [switch]$Stock)
$pa = if ($Arch -eq 'x64') { 'amd64' } else { 'arm64' }
$ErrorActionPreference = 'Stop'
function Log($m) { Write-Host "== $m" }
$m = Mount-DiskImage $Iso -PassThru; $dl = ($m | Get-Volume).DriveLetter
$img = "${dl}:\sources\install.esd"; if (-not (Test-Path $img)) { $img = "${dl}:\sources\install.wim" }
Log "Image $img"; Dism /Get-ImageInfo /ImageFile:$img
$idx = 1
$pro = Get-WindowsImage -ImagePath $img | Where-Object { $_.ImageName -eq 'Windows 10 Pro' -or $_.ImageName -eq 'Windows 11 Pro' } | Select-Object -First 1
if ($pro) { $idx = $pro.ImageIndex }
Log "Using index $idx ($($pro.ImageName))"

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

Log "Apply Windows ($Arch)"
if ($Stock) { Dism /Apply-Image /ImageFile:$img /Index:$idx /ApplyDir:W:\ }
else { Log "Compact OS (same files, compressed on disk)"; Dism /Apply-Image /ImageFile:$img /Index:$idx /ApplyDir:W:\ /Compact }
if ($LASTEXITCODE) { Get-Content C:\Windows\Logs\DISM\dism.log -Tail 80; throw 'apply failed' }
Dismount-DiskImage $Iso | Out-Null

Log "Allow offline account in OOBE (BypassNRO)"
reg load HKLM\OFFSW W:\Windows\System32\config\SOFTWARE
reg add "HKLM\OFFSW\Microsoft\Windows\CurrentVersion\OOBE" /v BypassNRO /t REG_DWORD /d 1 /f
[gc]::Collect(); Start-Sleep 2
for ($i=0; $i -lt 5; $i++) { reg unload HKLM\OFFSW; if ($LASTEXITCODE -eq 0) { break }; Start-Sleep 3 }

if (-not $Stock) {
Log "Remove Microsoft Defender and updates (nothing else changes)"
reg load HKLM\OFFSW W:\Windows\System32\config\SOFTWARE
reg load HKLM\OFFSY W:\Windows\System32\config\SYSTEM
$tw = @(
  'HKLM\OFFSW\Policies\Microsoft\Windows Defender|DisableAntiSpyware|1',
  'HKLM\OFFSW\Policies\Microsoft\Windows Defender\Real-Time Protection|DisableRealtimeMonitoring|1',
  'HKLM\OFFSW\Policies\Microsoft\Windows Defender\Real-Time Protection|DisableOnAccessProtection|1',
  'HKLM\OFFSW\Policies\Microsoft\Windows Defender\Spynet|SpynetReporting|0',
  'HKLM\OFFSW\Policies\Microsoft\Windows\System|EnableSmartScreen|0'
)
$tw += @(
  'HKLM\OFFSY\ControlSet001\Control\Power|HibernateEnabled|0',
  'HKLM\OFFSY\ControlSet001\Control\Power|HibernateEnabledDefault|0',
  'HKLM\OFFSY\ControlSet001\Control\Session Manager\Power|HiberbootEnabled|0'
)
foreach ($t in $tw) { $k,$n,$v = $t -split '\|'; reg add $k /v $n /t REG_DWORD /d $v /f | Out-Null }
foreach ($s in 'WinDefend','WdNisSvc','Sense','wuauserv','UsoSvc','WaaSMedicSvc','edgeupdate','edgeupdatem','DoSvc','SysMain','DiagTrack') {
  if (Test-Path "Registry::HKLM\OFFSY\ControlSet001\Services\$s") { reg add "HKLM\OFFSY\ControlSet001\Services\$s" /v Start /t REG_DWORD /d 4 /f | Out-Null } }
[gc]::Collect(); Start-Sleep 2
foreach ($h in 'HKLM\OFFSY','HKLM\OFFSW') { for ($i=0; $i -lt 5; $i++) { reg unload $h; if ($LASTEXITCODE -eq 0) { break }; Start-Sleep 3 } }
$global:LASTEXITCODE = 0
foreach ($t in 'Microsoft\Windows\Windows Defender','Microsoft\Windows\WindowsUpdate','Microsoft\Windows\UpdateOrchestrator','Microsoft\Windows\WaaSMedic') {
  $tp = "W:\Windows\System32\Tasks\$t"; if (Test-Path $tp) { Remove-Item $tp -Recurse -Force -ErrorAction SilentlyContinue } }

} else { Log "Stock Windows: Defender and Windows Update left as they are" }

Log "Local account in OOBE (Microsoft account bypass)"
New-Item -ItemType Directory W:\Windows\Panther -Force | Out-Null
# First boot runs on GitHub: Windows does its slow device setup ('Getting ready'), boots once
# into audit mode, then sysprep /oobe /shutdown (no generalize). The user's first boot starts at
# the normal OOBE (with the 'Hi' screen), already past device setup.
$oobe = @'
<?xml version="1.0" encoding="utf-8"?>
<unattend xmlns="urn:schemas-microsoft-com:unattend">
  <settings pass="oobeSystem">
    <component name="Microsoft-Windows-Shell-Setup" processorArchitecture="__PA__" publicKeyToken="31bf3856ad364e35" language="neutral" versionScope="nonSxS" xmlns:wcm="http://schemas.microsoft.com/WMIConfig/2002/State">
      <OOBE>
        <HideOnlineAccountScreens>true</HideOnlineAccountScreens>
      </OOBE>
    </component>
  </settings>
</unattend>
'@
$oobe = $oobe -replace '__PA__',$pa
$oobe | Set-Content W:\Windows\Panther\final.xml -Encoding utf8
@'
<?xml version="1.0" encoding="utf-8"?>
<unattend xmlns="urn:schemas-microsoft-com:unattend">
  <settings pass="oobeSystem">
    <component name="Microsoft-Windows-Deployment" processorArchitecture="__PA__" publicKeyToken="31bf3856ad364e35" language="neutral" versionScope="nonSxS" xmlns:wcm="http://schemas.microsoft.com/WMIConfig/2002/State">
      <Reseal>
        <Mode>Audit</Mode>
      </Reseal>
    </component>
  </settings>
  <settings pass="auditUser">
    <component name="Microsoft-Windows-Deployment" processorArchitecture="__PA__" publicKeyToken="31bf3856ad364e35" language="neutral" versionScope="nonSxS" xmlns:wcm="http://schemas.microsoft.com/WMIConfig/2002/State">
      <RunSynchronous>
        <RunSynchronousCommand wcm:action="add">
          <Order>1</Order>
          <Path>cmd /c echo prepared&gt; C:\Windows\Panther\prepared.txt</Path>
        </RunSynchronousCommand>
        <RunSynchronousCommand wcm:action="add">
          <Order>2</Order>
          <Path>cmd /c del /f /s /q C:\Windows\Temp\* &amp; defrag C: /L</Path>
        </RunSynchronousCommand>
        <RunSynchronousCommand wcm:action="add">
          <Order>3</Order>
          <Path>C:\Windows\System32\Sysprep\sysprep.exe /oobe /shutdown /quiet /unattend:C:\Windows\Panther\final.xml</Path>
        </RunSynchronousCommand>
      </RunSynchronous>
    </component>
  </settings>
</unattend>
'@ -replace '__PA__',$pa | Set-Content W:\Windows\Panther\unattend.xml -Encoding utf8

if (-not $Stock) {
  Log "Smaller disk: remove superseded component copies (nothing in use is removed)"
  Dism /Image:W:\ /Cleanup-Image /StartComponentCleanup /ResetBase
  $global:LASTEXITCODE = 0
}
Log "Smaller disk: drop the recovery image (Winre.wim) and leftovers"
Remove-Item W:\Windows\System32\Recovery\Winre.wim -Force -ErrorAction SilentlyContinue
Remove-Item W:\Windows\SoftwareDistribution\Download\* -Recurse -Force -ErrorAction SilentlyContinue
Remove-Item W:\Windows\Temp\* -Recurse -Force -ErrorAction SilentlyContinue
Remove-Item W:\Windows\WinSxS\ManifestCache\* -Force -ErrorAction SilentlyContinue
Remove-Item W:\Windows\WinSxS\Backup\* -Force -ErrorAction SilentlyContinue
Remove-Item W:\Windows\Logs\* -Recurse -Force -ErrorAction SilentlyContinue

Log "Boot files ($Arch)"
bcdboot W:\Windows /s S: /f UEFI /v
if ($LASTEXITCODE) {
  Log "Host bcdboot failed; using the image's own bcdboot"
  & W:\Windows\System32\bcdboot.exe W:\Windows /s S: /f UEFI /v
  if ($LASTEXITCODE) { Get-ChildItem S:\ -Recurse -ErrorAction SilentlyContinue | Select-Object FullName, Length | Format-Table -AutoSize; Get-Volume | Format-Table; throw 'bcdboot failed' }
}
New-Item -ItemType Directory S:\EFI\Boot -Force | Out-Null
Copy-Item W:\Windows\Boot\EFI\bootmgfw.efi S:\EFI\Boot\$(if ($Arch -eq 'x64') {'BOOTX64.EFI'} else {'BOOTAA64.EFI'}) -Force
Get-ChildItem S:\EFI -Recurse | Select-Object FullName, Length | Format-Table -AutoSize
Get-PSDrive W | Format-Table Name, Used, Free

@"
select vdisk file="$Out"
detach vdisk
"@ | Set-Content C:\w\dp2.txt -Encoding ascii
diskpart /s C:\w\dp2.txt
Get-Item $Out | Format-Table Name, @{n='MB';e={[math]::Round($_.Length/1MB)}}
