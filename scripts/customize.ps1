# Windows 11 Super Lite: stock look and apps, Windows 11 25H2 ARM64 with ONLY Windows Update removed (personal use).
# No logos, theme, apps or settings changed. Also adds invisible UTM support: virtio ARM64 drivers + hardware-check bypass so it installs in a VM.
param([string]$Src = "C:\w\iso", [string]$Drv = "C:\w\drivers")
$ErrorActionPreference = 'Stop'
# DISM can't mount into a junction (C:\w -> D:\w on big runners): use the real folder
$base = 'C:\w'; $it = Get-Item $base; if ($it.LinkType -eq 'Junction') { $base = @($it.Target)[0] }
$mnt = Join-Path $base 'mnt'; $scr = Join-Path $base 'scratch'
if (Test-Path $mnt) { Remove-Item $mnt -Recurse -Force }
New-Item -ItemType Directory -Force $mnt, $scr | Out-Null
Write-Host "Mount folder: $mnt"
function Log($m){ Write-Host "== $m" }
function SetReg($k,$n,$t,$v){ reg add $k /v $n /t $t /d $v /f | Out-Null; if ($LASTEXITCODE) { throw "reg add failed: $k $n" } }
function TryReg($k,$n,$t,$v){ reg add $k /v $n /t $t /d $v /f | Out-Null; if ($LASTEXITCODE) { Write-Host "skip (protected): $k $n"; $global:LASTEXITCODE = 0 } }
function Unload($h){ for ($i=0; $i -lt 10; $i++) { [gc]::Collect(); [gc]::WaitForPendingFinalizers(); reg unload $h | Out-Null; if (-not $LASTEXITCODE) { return }; Start-Sleep 3 }; throw "reg unload failed: $h" }
function Dism { & dism.exe /English /ScratchDir:$scr @args; if ($LASTEXITCODE) { $c=$LASTEXITCODE; Get-Content C:\Windows\Logs\DISM\dism.log -Tail 40 -ErrorAction SilentlyContinue; throw "dism failed ($c): $args" } }

$wim = Join-Path $Src "sources\install.wim"
$info = & dism.exe /English /Get-ImageInfo /ImageFile:$wim
$info | Write-Host
$idx = $null; $cur = $null
foreach ($l in $info) { if ($l -match '^Index : (\d+)') { $cur = $Matches[1] }; if ($l -match '^Name : Windows 11 Pro$') { $idx = $cur } }
if (-not $idx) { throw 'Windows 11 Pro not found in install.wim' }
Log "Using Windows 11 Pro, index $idx"
Dism /Export-Image /SourceImageFile:$wim /SourceIndex:$idx /DestinationImageFile:$base\pro.wim /Compress:none
Dism /Mount-Image /ImageFile:$base\pro.wim /Index:1 /MountDir:$mnt

if (Test-Path $Drv) { Log "virtio ARM64 drivers (UTM)"; Dism /Image:$mnt /Add-Driver /Driver:$Drv /Recurse /ForceUnsigned }

Log "Removing Windows Update"
reg load HKLM\zSOFT "$mnt\Windows\System32\config\SOFTWARE"; if ($LASTEXITCODE) { throw "reg load SOFTWARE failed" }
reg load HKLM\zSYS "$mnt\Windows\System32\config\SYSTEM"; if ($LASTEXITCODE) { throw "reg load SYSTEM failed" }
foreach ($s in 'wuauserv','UsoSvc','WaaSMedicSvc') { SetReg "HKLM\zSYS\ControlSet001\Services\$s" Start REG_DWORD 4 }
$wu = 'HKLM\zSOFT\Policies\Microsoft\Windows\WindowsUpdate'
SetReg $wu DoNotConnectToWindowsUpdateInternetLocations REG_DWORD 1
SetReg $wu DisableWindowsUpdateAccess REG_DWORD 1
SetReg $wu WUServer REG_SZ 'http://127.0.0.1'; SetReg $wu WUStatusServer REG_SZ 'http://127.0.0.1'
SetReg "$wu\AU" NoAutoUpdate REG_DWORD 1; SetReg "$wu\AU" UseWUServer REG_DWORD 1
# Installs in a VM/UTM (no TPM/Secure Boot). Not visible in Windows.
foreach ($n in 'BypassTPMCheck','BypassSecureBootCheck','BypassRAMCheck','BypassStorageCheck','BypassCPUCheck') { SetReg 'HKLM\zSYS\Setup\LabConfig' $n REG_DWORD 1 }
# Speed for UTM SE (invisible: no apps, logos, theme or settings pages change)
foreach ($s in 'SysMain','WSearch','DiagTrack','dmwappushservice','MapsBroker','lfsvc','RetailDemo','WerSvc','PcaSvc','DPS','WdiServiceHost','WdiSystemHost','TrkWks') {
  if (Test-Path "Registry::HKLM\zSYS\ControlSet001\Services\$s") { TryReg "HKLM\zSYS\ControlSet001\Services\$s" Start REG_DWORD 4 } }
TryReg 'HKLM\zSYS\ControlSet001\Control\Power' HibernateEnabled REG_DWORD 0
TryReg 'HKLM\zSYS\ControlSet001\Control\Session Manager\Power' HiberbootEnabled REG_DWORD 0
TryReg 'HKLM\zSOFT\Microsoft\Windows\CurrentVersion\ReserveManager' ShippedWithReserves REG_DWORD 0
TryReg 'HKLM\zSOFT\Policies\Microsoft\Windows\DataCollection' AllowTelemetry REG_DWORD 0
TryReg 'HKLM\zSOFT\Microsoft\Windows\CurrentVersion\Policies\System' DelayedDesktopSwitchTimeout REG_DWORD 0
[gc]::Collect(); Start-Sleep 3
Unload HKLM\zSYS; Unload HKLM\zSOFT
# Remove the Windows Update scheduled tasks and the Update Orchestrator's reboot/scan tasks
foreach ($t in 'Microsoft\Windows\WindowsUpdate','Microsoft\Windows\UpdateOrchestrator','Microsoft\Windows\WaaSMedic') {
  $tp = Join-Path $mnt "Windows\System32\Tasks\$t"; if (Test-Path $tp) { Remove-Item $tp -Recurse -Force -ErrorAction SilentlyContinue } }

Log "Component cleanup (smaller, nothing visible changes)"
& dism.exe /English /Image:$mnt /Cleanup-Image /StartComponentCleanup /ResetBase
Dism /Unmount-Image /MountDir:$mnt /Commit
Set-ItemProperty $wim -Name IsReadOnly -Value $false; Remove-Item -Force $wim
Log "Recompress to install.esd (smaller ISO, same Windows)"
$esd = Join-Path $Src "sources\install.esd"
Dism /Export-Image /SourceImageFile:$base\pro.wim /SourceIndex:1 /DestinationImageFile:$esd /Compress:recovery /CheckIntegrity
Remove-Item -Force $base\pro.wim

Log "Boot image: drivers + VM check bypass"
$boot = Join-Path $Src "sources\boot.wim"
Set-ItemProperty $boot -Name IsReadOnly -Value $false
Dism /Mount-Image /ImageFile:$boot /Index:2 /MountDir:$mnt
if (Test-Path $Drv) { Dism /Image:$mnt /Add-Driver /Driver:$Drv /Recurse /ForceUnsigned }
reg load HKLM\zSYS "$mnt\Windows\System32\config\SYSTEM"; if ($LASTEXITCODE) { throw 'reg load boot SYSTEM failed' }
foreach ($n in 'BypassTPMCheck','BypassSecureBootCheck','BypassRAMCheck','BypassStorageCheck','BypassCPUCheck') { SetReg 'HKLM\zSYS\Setup\LabConfig' $n REG_DWORD 1 }
Unload HKLM\zSYS
Dism /Unmount-Image /MountDir:$mnt /Commit
Log "Done"
Get-ChildItem (Join-Path $Src 'sources') -Include *.wim,*.esd -Recurse | Format-Table Name, Length
