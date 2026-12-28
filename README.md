# Space Pro for Mac and Windows

| Mac | Windows |
| :-: | :-: |
| <img src="mac/panel.png" alt="The Mac panel in light and dark mode" width="400"> | <img src="windows/panel.png" alt="The Windows panel in light and dark mode" width="400"> |

Control your SOUNDPEATS Space Pro headphones from the Mac menu bar or the Windows taskbar, the way you control AirPods. No phone needed.

- See the battery level
- Switch between Noise Cancellation, Transparency and Off
- Turn Game Mode, Movie Mode and Dual Device Connection on or off

## Install on a Mac

You need macOS 14 or later, and headphones already paired with your Mac.

1. Download **Space-Pro.dmg** from the [latest release](https://github.com/ouhoy/space-pro-menubar/releases/latest).
2. Open it and drag **Space Pro** into **Applications**.
3. Open Space Pro. macOS will block it the first time, because the app isn't notarized by Apple. Click **Done**.
4. Go to **System Settings → Privacy & Security**, scroll down, and click **Open Anyway**.
5. Allow Bluetooth when macOS asks.

Then click the headphones icon in the menu bar. Tick **Open at Login** to keep it there after a restart.

## Install on Windows

You need a 64-bit Windows 11 PC, and headphones already paired with it.

1. Download **SpacePro.exe** from the [latest release](https://github.com/ouhoy/space-pro-menubar/releases/latest).
2. Move it somewhere it can stay, such as your Documents folder.
3. Open it. Windows will say it protected your PC, because the app isn't signed. Click **More info**, then **Run anyway**.

The first start takes a few seconds while the app unpacks itself into your temp folder. After that the panel opens above the taskbar clock.

Windows keeps a new app's icon behind the **^** arrow on the taskbar: drag the headphones icon out of there to keep it in view. Opening `SpacePro.exe` again also brings the panel back. Tick **Open at Login** to start it with Windows.

## If something isn't working

- **"The headphones aren't answering":** they only talk to one app at a time. Close the SOUNDPEATS app on your phone. If that doesn't help, turn the headphones off and on.
- **It never connects on a Mac:** check that Space Pro is allowed in **System Settings → Privacy & Security → Bluetooth**.
- **Audio drops when you switch Dual Device Connection:** that's normal. The headphones reconnect, and the panel comes back after about 11 seconds.

The app only holds the connection while its panel is open, so the phone app works the rest of the time.

## Compatibility

| | Mac | Windows |
| --- | --- | --- |
| Tested with | Space Pro, firmware `ZKLXSPACEPRO_20250701_v1.0.17` | SOUNDPEATS C30, firmware `S22_20251209_v0.7.5` |
| Tested on | Apple silicon Mac, macOS 27 | 64-bit Windows 11 |
| Not tested | Intel Macs (the app includes a version for them) | Windows 10, ARM PCs |
| Finds headphones with | "Space Pro" in their Bluetooth name | "SOUNDPEATS" in their Bluetooth name |

The Windows version shows only the settings your headphones answer, so it isn't limited to the Space Pro.

## Build it yourself

The code for each version is in its own folder: [mac](mac) (Swift) and [windows](windows) (C# and WinUI 3).

**Mac:** with Xcode or Apple's command line tools installed, run this from the `mac` folder:

```sh
./build.sh       # builds Space Pro.app
./build.sh dmg   # also packs Space-Pro.dmg
```

**Windows:** install the [.NET 10 SDK](https://dotnet.microsoft.com/download) and run this in PowerShell from the `windows` folder:

```powershell
.\build.ps1   # builds dist\SpacePro.exe
```

If the code is in a WSL folder, the build goes to `%LOCALAPPDATA%\SpaceProBuild\dist` instead.

## Credits

The Bluetooth commands were worked out by [OpenPeats](https://github.com/Wasabules/OpenPeats), [peats](https://github.com/hamidriaz1998/peats) and [PairFree](https://github.com/Omega-Destroyer/PairFree), then checked on a real Space Pro. [Protocol.swift](mac/Protocol.swift) describes the ones used here.

This is an unofficial app. It isn't made or endorsed by SOUNDPEATS.
