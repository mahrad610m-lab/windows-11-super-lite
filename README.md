# Windows 11 Super Lite (personal)

Private, personal-use build of Microsoft's Windows 11 25H2 ARM64 (from Microsoft's own update servers via UUP dump), stripped and tuned for UTM SE / AOK VM.

- Keeps: everything in stock Windows 11 (apps, OOBE, logos, settings) untouched.
- Removes: Windows Update. Turns off heavy background services (SysMain, Search indexing, telemetry, diagnostics), hibernation and reserved storage for speed in UTM SE.
- Adds (invisible): virtio ARM64 drivers and hardware-check bypass so it installs in UTM.

Run the "Build Windows 11 Super Lite (ARM64)" workflow. The ISO lands in a private prerelease in parts; join them before use.
Not for redistribution.
