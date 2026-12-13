# Windows 11 Super Lite: stock look and apps, Windows 11 25H2 ARM64 with ONLY Windows Update removed (personal use).
# No logos, theme, apps or settings changed. Also adds invisible UTM support: virtio ARM64 drivers + hardware-check bypass so it installs in a VM.
param([string]$Src = "C:\w\iso", [string]$Drv = "C:\w\drivers")
$ErrorActionPreference = 'Continue'
$mnt = "C:\w\mnt"; New-Item -ItemType Directory -Force $mnt | Out-Null
function Log($m){ Write-Host "== $m" }
function R($k,$n,$t,$v){ reg add $k /v $n /t $t /d $v /f | Out-Null }

$wim = Join-Path $Src "sources\install.wim"
$idx = (Get-WindowsImage -ImagePath $wim | Where-Object { $_.ImageName -eq 'Windows 11 Pro' } | Select-Object -First 1).ImageIndex
if (-not $idx) { $idx = 1 }
Log "Using index $idx"
Export-WindowsImage -SourceImagePath $wim -SourceIndex $idx -DestinationImagePath C:\w\pro.wim -CompressionType none | Out-Null
Mount-WindowsImage -ImagePath C:\w\pro.wim -Index 1 -Path $mnt | Out-Null

if (Test-Path $Drv) { Log "virtio ARM64 drivers (UTM)"; Add-WindowsDriver -Path $mnt -Driver $Drv -Recurse -ForceUnsigned | Out-Null }

Log "Removing Windows Update"
reg load HKLM\zSOFT "$mnt\Windows\System32\config\SOFTWARE" | Out-Null
reg load HKLM\zSYS  "$mnt\Windows\System32\config\SYSTEM" | Out-Null
foreach ($s in 'wuauserv','UsoSvc','WaaSMedicSvc') { R "HKLM\zSYS\ControlSet001\Services\$s" Start REG_DWORD 4 }
$wu = 'HKLM\zSOFT\Policies\Microsoft\Windows\WindowsUpdate'
R $wu DoNotConnectToWindowsUpdateInternetLocations REG_DWORD 1
R $wu DisableWindowsUpdateAccess REG_DWORD 1
R $wu WUServer REG_SZ 'http://127.0.0.1'; R $wu WUStatusServer REG_SZ 'http://127.0.0.1'
R "$wu\AU" NoAutoUpdate REG_DWORD 1; R "$wu\AU" UseWUServer REG_DWORD 1
# Installs in a VM/UTM (no TPM/Secure Boot). Not visible in Windows.
foreach ($n in 'BypassTPMCheck','BypassSecureBootCheck','BypassRAMCheck','BypassStorageCheck','BypassCPUCheck') { R 'HKLM\zSYS\Setup\LabConfig' $n REG_DWORD 1 }
# Speed for UTM SE (invisible: no apps, logos, theme or settings pages change)
foreach ($s in 'SysMain','WSearch','DiagTrack','dmwappushservice','MapsBroker','lfsvc','RetailDemo','WerSvc','PcaSvc','DPS','WdiServiceHost','WdiSystemHost','TrkWks') {
  if (Test-Path "Registry::HKLM\zSYS\ControlSet001\Services\$s") { R "HKLM\zSYS\ControlSet001\Services\$s" Start REG_DWORD 4 } }
R 'HKLM\zSYS\ControlSet001\Control\Power' HibernateEnabled REG_DWORD 0
R 'HKLM\zSYS\ControlSet001\Control\Session Manager\Power' HiberbootEnabled REG_DWORD 0
R 'HKLM\zSOFT\Microsoft\Windows\CurrentVersion\ReserveManager' ShippedWithReserves REG_DWORD 0
R 'HKLM\zSOFT\Policies\Microsoft\Windows\DataCollection' AllowTelemetry REG_DWORD 0
R 'HKLM\zSOFT\Microsoft\Windows\CurrentVersion\Policies\System' DelayedDesktopSwitchTimeout REG_DWORD 0
[gc]::Collect(); Start-Sleep 3
reg unload HKLM\zSYS | Out-Null; reg unload HKLM\zSOFT | Out-Null
# Remove the Windows Update scheduled tasks and the Update Orchestrator's reboot/scan tasks
foreach ($t in 'Microsoft\Windows\WindowsUpdate','Microsoft\Windows\UpdateOrchestrator','Microsoft\Windows\WaaSMedic') {
  $tp = Join-Path $mnt "Windows\System32\Tasks\$t"; if (Test-Path $tp) { Remove-Item $tp -Recurse -Force -ErrorAction SilentlyContinue } }

Log "Component cleanup (smaller, nothing visible changes)"
dism /English /Image:$mnt /Cleanup-Image /StartComponentCleanup /ResetBase
Dismount-WindowsImage -Path $mnt -Save | Out-Null
Set-ItemProperty $wim -Name IsReadOnly -Value $false; Remove-Item -Force $wim
Export-WindowsImage -SourceImagePath C:\w\pro.wim -SourceIndex 1 -DestinationImagePath $wim -CompressionType max | Out-Null
Remove-Item -Force C:\w\pro.wim

Log "Boot image: drivers + VM check bypass"
$boot = Join-Path $Src "sources\boot.wim"
Set-ItemProperty $boot -Name IsReadOnly -Value $false
Mount-WindowsImage -ImagePath $boot -Index 2 -Path $mnt | Out-Null
if (Test-Path $Drv) { Add-WindowsDriver -Path $mnt -Driver $Drv -Recurse -ForceUnsigned | Out-Null }
reg load HKLM\zSYS "$mnt\Windows\System32\config\SYSTEM" | Out-Null
foreach ($n in 'BypassTPMCheck','BypassSecureBootCheck','BypassRAMCheck','BypassStorageCheck','BypassCPUCheck') { R 'HKLM\zSYS\Setup\LabConfig' $n REG_DWORD 1 }
[gc]::Collect(); Start-Sleep 2; reg unload HKLM\zSYS | Out-Null
Dismount-WindowsImage -Path $mnt -Save | Out-Null
Log "Done"
Get-ChildItem (Join-Path $Src 'sources') -Filter *.wim | Format-Table Name, Length
