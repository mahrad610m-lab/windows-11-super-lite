# Windows 11 Super Lite - customize an extracted ARM64 25H2 ISO folder (personal use only)
param([string]$Src = "C:\w\iso", [string]$Drv = "C:\w\drivers")
$ErrorActionPreference = 'Continue'
$mnt = "C:\w\mnt"; New-Item -ItemType Directory -Force $mnt | Out-Null
function Log($m){ Write-Host "== $m" }

# ---------- install image ----------
$wim = Join-Path $Src "sources\install.wim"
if (-not (Test-Path $wim)) { $wim = Join-Path $Src "sources\install.esd" }
$idx = (Get-WindowsImage -ImagePath $wim | Where-Object { $_.ImageName -match 'Pro$|Professional$' -and $_.ImageName -notmatch 'N$|Education|Workstation' } | Select-Object -First 1).ImageIndex
if (-not $idx) { $idx = 1 }
Log "Using index $idx from $wim"
Export-WindowsImage -SourceImagePath $wim -SourceIndex $idx -DestinationImagePath C:\w\pro.wim -CompressionType none | Out-Null
Mount-WindowsImage -ImagePath C:\w\pro.wim -Index 1 -Path $mnt | Out-Null

Log "Removing bloat apps"
$appPatterns = 'Clipchamp|BingNews|BingWeather|BingSearch|GamingApp|GetHelp|Getstarted|OfficeHub|Solitaire|People|PowerAutomate|Todos|WindowsAlarms|FeedbackHub|WindowsMaps|SoundRecorder|Xbox|YourPhone|ZuneMusic|ZuneVideo|Family|QuickAssist|OutlookForWindows|Teams|DevHome|Copilot|549981C3F5F10|windowscommunicationsapps|CrossDevice|PCManager|StartExperiencesApp|Client.WebExperience|WidgetsPlatformRuntime|Windows.Ai|MicrosoftStickyNotes|WindowsCamera|ApplicationCompatibilityEnhancements'
Get-AppxProvisionedPackage -Path $mnt | Where-Object { $_.PackageName -match $appPatterns } | ForEach-Object {
  Log "  app $($_.DisplayName)"; Remove-AppxProvisionedPackage -Path $mnt -PackageName $_.PackageName | Out-Null }

Log "Removing optional capabilities"
$capPatterns = 'Browser.InternetExplorer|MathRecognizer|Hello.Face|Media.WindowsMediaPlayer|WordPad|StepsRecorder|QuickAssist|PowerShell.ISE|Language.Handwriting|Language.OCR|Language.Speech|Language.TextToSpeech|Wallpapers.Extended|Print.Fax.Scan|OneSync|Windows.Kernel.LA57'
Get-WindowsCapability -Path $mnt | Where-Object { $_.State -eq 'Installed' -and $_.Name -match $capPatterns } | ForEach-Object {
  Log "  cap $($_.Name)"; Remove-WindowsCapability -Path $mnt -Name $_.Name | Out-Null }

Log "Disabling heavy optional features"
foreach ($f in 'Recall','WorkFolders-Client','Printing-XPSServices-Features','MediaPlayback','MicrosoftWindowsPowerShellV2Root','SmbDirect') {
  Disable-WindowsOptionalFeature -Path $mnt -FeatureName $f -Remove -NoRestart -ErrorAction SilentlyContinue | Out-Null }

Log "Removing OneDrive setup, WinRE, Edge update tasks"
foreach ($p in "Windows\System32\OneDriveSetup.exe","Windows\SysWOW64\OneDriveSetup.exe","Windows\System32\Recovery\winre.wim") {
  $fp = Join-Path $mnt $p; if (Test-Path $fp) { takeown /f $fp | Out-Null; icacls $fp /grant Administrators:F | Out-Null; Remove-Item -Force $fp } }
Get-ChildItem (Join-Path $mnt 'Windows\System32\Tasks') -Recurse -Filter '*OneDrive*' -ErrorAction SilentlyContinue | Remove-Item -Force -ErrorAction SilentlyContinue

if (Test-Path $Drv) { Log "Injecting virtio ARM64 drivers (UTM)"; Add-WindowsDriver -Path $mnt -Driver $Drv -Recurse -ForceUnsigned | Out-Null }

Log "Offline registry"
reg load HKLM\zSOFT "$mnt\Windows\System32\config\SOFTWARE" | Out-Null
reg load HKLM\zSYS  "$mnt\Windows\System32\config\SYSTEM" | Out-Null
reg load HKLM\zDEF  "$mnt\Users\Default\ntuser.dat" | Out-Null
function R($k,$n,$t,$v){ reg add $k /v $n /t $t /d $v /f | Out-Null }
# Windows Update: off for good
foreach ($s in 'wuauserv','UsoSvc','WaaSMedicSvc','DoSvc') { R "HKLM\zSYS\ControlSet001\Services\$s" Start REG_DWORD 4 }
$wu = 'HKLM\zSOFT\Policies\Microsoft\Windows\WindowsUpdate'
R $wu DoNotConnectToWindowsUpdateInternetLocations REG_DWORD 1
R $wu DisableWindowsUpdateAccess REG_DWORD 1
R $wu WUServer REG_SZ 'http://127.0.0.1'; R $wu WUStatusServer REG_SZ 'http://127.0.0.1'
R "$wu\AU" NoAutoUpdate REG_DWORD 1; R "$wu\AU" UseWUServer REG_DWORD 1
R 'HKLM\zSOFT\Policies\Microsoft\Windows\DriverSearching' DontSearchWindowsUpdate REG_DWORD 1
R 'HKLM\zSOFT\Microsoft\WindowsUpdate\UX\Settings' HideMCTLink REG_DWORD 1
# Hardware checks off (VMs / UTM), offline local account allowed, OOBE kept
foreach ($n in 'BypassTPMCheck','BypassSecureBootCheck','BypassRAMCheck','BypassStorageCheck','BypassCPUCheck') { R 'HKLM\zSYS\Setup\LabConfig' $n REG_DWORD 1 }
R 'HKLM\zSYS\Setup\MoSetup' AllowUpgradesWithUnsupportedTPMOrCPU REG_DWORD 1
R 'HKLM\zSOFT\Microsoft\Windows\CurrentVersion\OOBE' BypassNRO REG_DWORD 1
# Lighter: no reserved storage, no telemetry/ads/auto-installed apps, no Copilot/Recall/widgets
R 'HKLM\zSOFT\Microsoft\Windows\CurrentVersion\ReserveManager' ShippedWithReserves REG_DWORD 0
R 'HKLM\zSOFT\Policies\Microsoft\Windows\DataCollection' AllowTelemetry REG_DWORD 0
R 'HKLM\zSOFT\Policies\Microsoft\Windows\CloudContent' DisableWindowsConsumerFeatures REG_DWORD 1
R 'HKLM\zSOFT\Policies\Microsoft\Windows\WindowsCopilot' TurnOffWindowsCopilot REG_DWORD 1
R 'HKLM\zSOFT\Policies\Microsoft\Windows\WindowsAI' DisableAIDataAnalysis REG_DWORD 1
R 'HKLM\zSOFT\Policies\Microsoft\Dsh' AllowNewsAndInterests REG_DWORD 0
R 'HKLM\zSOFT\Policies\Microsoft\Windows\Windows Search' AllowCortana REG_DWORD 0
R 'HKLM\zSOFT\Microsoft\PolicyManager\current\device\Start' ConfigureStartPins REG_SZ '{"pinnedList":[]}'
foreach ($n in 'ContentDeliveryAllowed','OemPreInstalledAppsEnabled','PreInstalledAppsEnabled','SilentInstalledAppsEnabled','SubscribedContentEnabled','SystemPaneSuggestionsEnabled','SoftLandingEnabled') {
  R 'HKLM\zDEF\Software\Microsoft\Windows\CurrentVersion\ContentDeliveryManager' $n REG_DWORD 0 }
reg delete 'HKLM\zDEF\Software\Microsoft\Windows\CurrentVersion\Run' /v OneDriveSetup /f 2>$null | Out-Null
# Speed for slow emulated CPUs (UTM SE): fewer background services, no animations/transparency, no hibernation
foreach ($s in 'SysMain','WSearch','DiagTrack','dmwappushservice','MapsBroker','lfsvc','RetailDemo','WerSvc','PcaSvc','DPS','WdiServiceHost','WdiSystemHost','TrkWks','Fax','XblAuthManager','XblGameSave','XboxNetApiSvc','XboxGipSvc') {
  if (Test-Path "Registry::HKLM\zSYS\ControlSet001\Services\$s") { R "HKLM\zSYS\ControlSet001\Services\$s" Start REG_DWORD 4 } }
R 'HKLM\zSYS\ControlSet001\Control\Power' HibernateEnabled REG_DWORD 0
R 'HKLM\zSYS\ControlSet001\Control\Session Manager\Power' HiberbootEnabled REG_DWORD 0
R 'HKLM\zDEF\Software\Microsoft\Windows\CurrentVersion\Explorer\VisualEffects' VisualFXSetting REG_DWORD 2
R 'HKLM\zDEF\Software\Microsoft\Windows\CurrentVersion\Themes\Personalize' EnableTransparency REG_DWORD 0
R 'HKLM\zDEF\Control Panel\Desktop\WindowMetrics' MinAnimate REG_SZ 0
R 'HKLM\zDEF\Software\Microsoft\Windows\CurrentVersion\Explorer\Advanced' TaskbarAnimations REG_DWORD 0
R 'HKLM\zDEF\Software\Microsoft\Windows\CurrentVersion\Explorer\Advanced' TaskbarDa REG_DWORD 0
R 'HKLM\zDEF\Software\Microsoft\Windows\CurrentVersion\Explorer\Advanced' ShowCopilotButton REG_DWORD 0
R 'HKLM\zSOFT\Policies\Microsoft\Windows\System' EnableActivityFeed REG_DWORD 0
[gc]::Collect(); Start-Sleep 3
reg unload HKLM\zDEF | Out-Null; reg unload HKLM\zSYS | Out-Null; reg unload HKLM\zSOFT | Out-Null

Log "Component cleanup (ResetBase)"
dism /English /Image:$mnt /Cleanup-Image /StartComponentCleanup /ResetBase
Dismount-WindowsImage -Path $mnt -Save | Out-Null
Set-ItemProperty $wim -Name IsReadOnly -Value $false; Remove-Item -Force $wim
# LZX (max) wim: smaller than none, much faster to unpack than ESD on slow emulated CPUs
Export-WindowsImage -SourceImagePath C:\w\pro.wim -SourceIndex 1 -DestinationImagePath (Join-Path $Src "sources\install.wim") -DestinationName "Windows 11 Super Lite" -CompressionType max | Out-Null
Remove-Item -Force C:\w\pro.wim

# ---------- boot image (setup only) ----------
Log "Boot image"
$boot = Join-Path $Src "sources\boot.wim"
Set-ItemProperty $boot -Name IsReadOnly -Value $false
Mount-WindowsImage -ImagePath $boot -Index 2 -Path $mnt | Out-Null
if (Test-Path $Drv) { Add-WindowsDriver -Path $mnt -Driver $Drv -Recurse -ForceUnsigned | Out-Null }
reg load HKLM\zSYS "$mnt\Windows\System32\config\SYSTEM" | Out-Null
foreach ($n in 'BypassTPMCheck','BypassSecureBootCheck','BypassRAMCheck','BypassStorageCheck','BypassCPUCheck') { reg add 'HKLM\zSYS\Setup\LabConfig' /v $n /t REG_DWORD /d 1 /f | Out-Null }
[gc]::Collect(); Start-Sleep 2; reg unload HKLM\zSYS | Out-Null
Dismount-WindowsImage -Path $mnt -Save | Out-Null
Log "Done"
Get-ChildItem (Join-Path $Src 'sources') -Filter *.wim | Format-Table Name, Length
