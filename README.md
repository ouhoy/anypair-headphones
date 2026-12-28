# Space Pro for Mac

Control your SOUNDPEATS Space Pro headphones from the Mac menu bar, the way you control AirPods. No phone needed.

There is also a [Windows version](#windows).

![The Space Pro panel in light and dark mode](panel.png)

- See the battery level
- Switch between Noise Cancellation, Transparency and Off
- Turn Game Mode, Movie Mode and Dual Device Connection on or off

## Install

You need macOS 14 or later, and headphones already paired with your Mac.

1. Download **Space-Pro.dmg** from the [latest release](https://github.com/ouhoy/space-pro-menubar/releases/latest).
2. Open it and drag **Space Pro** into **Applications**.
3. Open Space Pro. macOS will block it the first time, because the app isn't notarized by Apple. Click **Done**.
4. Go to **System Settings → Privacy & Security**, scroll down, and click **Open Anyway**.
5. Allow Bluetooth when macOS asks.

Then click the headphones icon in the menu bar. Tick **Open at Login** to keep it there after a restart.

## If something isn't working

- **"The headphones aren't answering":** they only talk to one app at a time. Close the SOUNDPEATS app on your phone. If that doesn't help, turn the headphones off and on.
- **It never connects:** check that Space Pro is allowed in **System Settings → Privacy & Security → Bluetooth**.
- **Audio drops when you switch Dual Device Connection:** that's normal. The headphones reconnect, and the panel comes back after about 11 seconds.

The app only holds the connection while its panel is open, so the phone app works the rest of the time.

## Build it yourself

With Xcode or Apple's command line tools installed:

```sh
./build.sh       # builds Space Pro.app
./build.sh dmg   # also packs Space-Pro.dmg
```

## Windows

There is a Windows version too, built with WinUI 3. It looks for connected headphones with "SOUNDPEATS" in their Bluetooth name and shows only the settings they answer, so it isn't limited to the Space Pro.

![The Windows panel in light and dark mode](windows/panel.png)

You need a 64-bit Windows 11 PC, and headphones already paired with it.

1. Download **SpacePro.exe** from the [latest release](https://github.com/ouhoy/space-pro-menubar/releases/latest).
2. Move it somewhere it can stay, such as your Documents folder.
3. Open it. Windows will say it protected your PC, because the app isn't signed. Click **More info**, then **Run anyway**.

The first start takes a few seconds while the app unpacks itself into your temp folder. After that the panel opens above the taskbar clock. Windows keeps a new app's icon behind the **^** arrow on the taskbar: drag the headphones icon out of there to keep it in view. Opening `SpacePro.exe` again also brings the panel back. Tick **Open at Login** to start it with Windows.

To build it yourself, install the [.NET 10 SDK](https://dotnet.microsoft.com/download) and run this in PowerShell from the [windows](windows) folder:

```powershell
.\build.ps1   # builds dist\SpacePro.exe
```

If the code is in a WSL folder, the build goes to `%LOCALAPPDATA%\SpaceProBuild\dist` instead.

The Windows version has been run with a SOUNDPEATS C30 on firmware `S22_20251209_v0.7.5`, on 64-bit Windows 11. It hasn't been tried on Windows 10 or on ARM PCs.

## Compatibility

Tested with a Space Pro on firmware `ZKLXSPACEPRO_20250701_v1.0.17`, on an Apple silicon Mac running macOS 27. The app also includes an Intel version, which hasn't been tested. It only looks for headphones with "Space Pro" in their Bluetooth name.

## Credits

The Bluetooth commands were worked out by [OpenPeats](https://github.com/Wasabules/OpenPeats), [peats](https://github.com/hamidriaz1998/peats) and [PairFree](https://github.com/Omega-Destroyer/PairFree), then checked on a real Space Pro. [Protocol.swift](Protocol.swift) describes the ones used here.

This is an unofficial app. It isn't made or endorsed by SOUNDPEATS.
