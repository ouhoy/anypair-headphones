<img src="logo/logo.png" alt="The logo: orange headphones whose ear cups are two switches" width="112">

# Anypair Headphones

**Your headphones, one click away.**

| Mac | Windows |
| :-: | :-: |
| <img src="mac/panel.png" alt="The Mac panel with SOUNDPEATS Space Pro, and with oraimo SpaceBuds Fit in dark mode" width="400"> | <img src="windows/panel.png" alt="The Windows panel with SOUNDPEATS C30, and with oraimo SpaceBuds Fit in dark mode" width="400"> |

Control your headphones and earbuds from the Mac menu bar or the Windows taskbar, the way you control AirPods. No phone needed.

The goal is one app for any pair, whatever the brand. It works with four brands so far, and we're adding more brands and models:

- **SOUNDPEATS:** Space Pro, C30 and, most likely, [nearly every other model](#which-models-work)
- **oraimo:** SpaceBuds Fit and, most likely, [nearly every other model](#which-models-work), such as FreePods 4, BoomPop Pro and OpenSnap
- **Nothing and CMF:** most likely [every model](#which-models-work), such as Ear (3), Headphone (1) and CMF Buds Pro 2. New, and not tried on a real pair yet

It used to be called Space Pro, after the headphones it started with.

**Want yours added?** [Fill in this form](https://github.com/ouhoy/anypair-headphones/issues/new?template=headphones.yml) and tell us the brand and model.

## What it does

- See the battery level. On oraimo, Nothing and CMF earbuds, see each earbud's and the case's, and which are charging
- Switch between Noise Cancellation, Transparency and Off
- Turn Game Mode, Movie Mode and Dual Device Connection on or off
- Turn Spatial Audio and In-Ear Detection on or off, on models such as oraimo SpaceBuds Fit and Nothing Ear (3)

The panel shows only the settings your model has. With two pairs connected, it opens on the one you're listening to; click the name at the top to switch. If your headphones can't be controlled yet, it says so and links to the form for asking.

## Install on a Mac

You need macOS 14 or later, and headphones already paired with your Mac.

1. Download **Anypair-Headphones.dmg** from the [latest release](https://github.com/ouhoy/anypair-headphones/releases/latest).
2. Open it and drag **Anypair Headphones** into **Applications**.
3. Open Anypair Headphones. macOS will block it the first time, because the app isn't notarized by Apple. Click **Done**.
4. Go to **System Settings → Privacy & Security**, scroll down, and click **Open Anyway**.
5. Allow Bluetooth when macOS asks.

Then click the headphones icon in the menu bar. Tick **Open at Login** to keep it there after a restart.

## Install on Windows

You need a 64-bit Windows 11 PC, and headphones already paired with it.

1. Download **Anypair-Headphones-Setup.exe** from the [latest release](https://github.com/ouhoy/anypair-headphones/releases/latest).
2. Open it. Windows will say it protected your PC, because the installer isn't signed. Click **More info**, then **Run anyway**.
3. Click **Install**, then **Finish**.

The first start takes a few seconds while the app unpacks itself into your temp folder. After that the panel opens above the taskbar clock.

It installs for you only, so Windows doesn't ask for an administrator. To remove it, go to **Settings → Apps → Installed apps**. If you've been using the app without installing it, the installer closes it and takes over, and you can delete the old file. If you'd rather not install anything, download `Anypair-Headphones.exe` instead.

Windows keeps a new app's icon behind the **^** arrow on the taskbar: drag the headphones icon out of there to keep it in view. Opening Anypair Headphones again from the Start menu also brings the panel back. Tick **Open at Login** to start it with Windows.

## Updates

When a newer version is out, the panel says so and shows an **Update** button. Click it, and the app downloads the new version from GitHub, checks it against the fingerprint GitHub lists for it, and restarts as the new version. A Mac will then ask you to allow Bluetooth again. If something goes wrong, the app stays as it is and opens the download page.

The app asks GitHub about new versions at most once a day, when you open the panel, and sends nothing about you or your headphones.

Versions before 1.3 can't do this, so get 1.3 yourself: quit the app, then install the [latest release](https://github.com/ouhoy/anypair-headphones/releases/latest) in place of the old one.

## If something isn't working

- **"The headphones aren't answering":** they only talk to one app at a time. Close their app on your phone. If that doesn't help, turn the headphones off and on. If it never works, your model may be [one that can't](#which-models-work).
- **It never connects on a Mac:** check that Anypair Headphones is allowed in **System Settings → Privacy & Security → Bluetooth**.
- **The case's battery is missing:** the earbuds only know it some of the time, usually while one of them is in the case.
- **oraimo models don't show their settings:** close the oraimo app on your phone. While it's open, they only talk to it. Otherwise it takes 2 or 3 seconds, or up to 30 the first time.
- **Audio drops when you switch Dual Device Connection:** that's normal for SOUNDPEATS. The headphones reconnect, and the panel comes back after about 11 seconds. If they don't come back by themselves, reconnect them from your computer's Bluetooth menu.

The app only holds the connection while its panel is open, so the phone app works the rest of the time.

## Which models work

| Brand | Model | Noise control | Game Mode | Movie Mode | Dual Device | Tried with this app |
| --- | --- | :-: | :-: | :-: | :-: | --- |
| SOUNDPEATS | Space Pro | ✓ | ✓ | ✓ | ✓ | Yes, on a Mac |
| SOUNDPEATS | C30 | ✓ | ✓ | ✓ | ✓ | Yes, on Windows |
| SOUNDPEATS | T3 Pro | ✓ | ✓ | ✓ | ✓ | Not yet |
| SOUNDPEATS | H3, Air5 Pro+, Aura Nebula | ✓ | ✓ | | ✓ | Not yet |
| SOUNDPEATS | Air4 Pro | ✓ | ✓ | | | Not yet |
| SOUNDPEATS | POP Clip2 | | ✓ | ✓ | ✓ | Not yet |
| SOUNDPEATS | Clip1 | | ✓ | | ✓ | Not yet |
| oraimo | SpaceBuds Fit | ✓ | ✓ | | ✓ | Yes, on a Mac. Not yet on Windows |
| oraimo | SpaceBuds, SpaceBuds 2, 2i, N, Pro, Pro 2 and Z, FreePods Pro+, Necklace 5, BoomPop N, BoomPop Pro | ✓ | ✓ | | ✓ | Not yet |
| oraimo | FreePods 4, SpacePods, SpaceBuds Neo+, SpaceBuds Lite 2+, BoomPop 3 | ✓ | ✓ | | | Not yet |
| oraimo | OpenSnap, OpenSnap 2, Air, N and N2, OpenArc, OpenCirclet 2, OpenLoop, SpaceArc, Necklace Neo, BoomPop Air, BoomPop Lite | | ✓ | | ✓ | Not yet |
| oraimo | FreePods 3C, Lite and Neo, AirBuds 4, Riff 2, SpaceBuds Neo, Air, Air+, Air 2, Lite, Lite 2 and MOCO, OpenSnap HAYATO, OpenSnap N3, OpenArc Air, Necklace Lite, BoomPop2, BoomPop2S | | ✓ | | | Not yet |
| Nothing | Ear, Ear (2), (3), (3a) and (a), Headphone (1), (1) Pro and (a) | ✓ | ✓ | | ✓ | Not yet |
| Nothing | Ear (1) | ✓ | ✓ | | | Not yet |
| Nothing | Ear (open) | | ✓ | | ✓ | Not yet |
| Nothing | Ear (stick) | | ✓ | | | Not yet |
| CMF | Buds, Buds 2, 2 Plus, 2a, Neo and Pro 2, Headphone Pro, Neckband Pro | ✓ | ✓ | | ✓ | Not yet |
| CMF | Buds Pro | ✓ | ✓ | | | Not yet |
| CMF | Clip Pro | | ✓ | | ✓ | Not yet |

- **Not yet** means the model should work, but nobody has told us it does. For SOUNDPEATS, owners' recordings collected by [PairFree](https://github.com/Omega-Destroyer/PairFree) show it answering the same commands. For oraimo, the features come from oraimo's shop and from [oraimo-sound-desktop](https://github.com/0xKernelEclipse/oraimo-sound-desktop)'s list of models, so a few ticks may be wrong. For Nothing and CMF, they come from PairFree, whose users have tried 11 of these models with that app. The panel goes by what your pair answers, not by this table.
- **Other SOUNDPEATS models** will probably work, because the official app uses the same commands for nearly all of them. The app finds any headphones with "SOUNDPEATS" in their Bluetooth name.
- **Capsule3 Pro and Capsule3 Pro+** won't work. They use a different system.
- **oraimo models use one of two sets of commands**, depending on their chip, and the app picks one by the name. So it needs "oraimo" and the model in the Bluetooth name: if you renamed yours, change it back. New models in the families above will probably work too. Speakers and watches won't show up.
- **Spatial Audio on oraimo** is missing for the models with a Bluetrum chip, such as FreePods 4 and SpaceBuds Pro, because its command isn't known for sure.
- **On Nothing and CMF,** Game Mode is what their app calls Low Lag Mode. Noise Cancellation comes back at the strength you last used. The app goes by the Bluetooth name here too, so it needs "Nothing" or "CMF" and the model in it.
- **Other brands** can't be controlled yet. Each brand has its own commands, so each one has to be added and tried on a real pair. [Tell us which you have](https://github.com/ouhoy/anypair-headphones/issues/new?template=headphones.yml), and say if you can help try it.
- **AirPods and Beats** have controls on a Mac already: click Sound in Control Center. On Windows they can't be added, because Windows keeps apps away from the connection they use.

If you try a model that isn't marked Yes, please [say how it went](https://github.com/ouhoy/anypair-headphones/issues/new?template=headphones.yml).

On SOUNDPEATS earbuds, the battery level is the left earbud's. On the H3 and Air5 Pro+, turning on Dual Device Connection turns LDAC off, and Game Mode only works while LDAC is off.

## Tested on

| | Mac | Windows |
| --- | --- | --- |
| Computer | Apple silicon Mac, macOS 27 | 64-bit Windows 11 |
| Headphones | Space Pro, firmware `ZKLXSPACEPRO_20250701_v1.0.17`; oraimo SpaceBuds Fit, firmware 2.4.0 | C30, firmware `S22_20251209_v0.7.5` |
| Not tested | Intel Macs (the app includes a version for them) | Windows 10, ARM PCs, oraimo earbuds |

No Nothing or CMF pair has been tried on either one. The app passes checks with answers recorded from real ones.

## Build it yourself

The code for each version is in its own folder: [mac](mac) (Swift) and [windows](windows) (C# and WinUI 3).

**Mac:** with Xcode 26 or later installed, run this from the `mac` folder:

```sh
./build.sh       # builds Anypair Headphones.app
./build.sh dmg   # also packs Anypair-Headphones.dmg
```

**Windows:** install the [.NET 10 SDK](https://dotnet.microsoft.com/download) and run this in PowerShell from the `windows` folder:

```powershell
.\build.ps1         # builds dist\SpacePro.exe
.\build.ps1 setup   # also makes dist\Anypair-Headphones-Setup.exe
```

The installer also needs [Inno Setup](https://jrsoftware.org/isdl.php) 6.7 or later. If the code is in a WSL folder, the build goes to `%LOCALAPPDATA%\SpaceProBuild\dist` instead.

The logo is in its own folder too: [make.py](logo/make.py) draws every version of it for both apps, and the pictures in the installers.

**To publish a new version:** set the same version number in [Info.plist](mac/Info.plist) and [SpacePro.csproj](windows/SpacePro.csproj), then add `Anypair-Headphones.dmg`, `Anypair-Headphones-Setup.exe` and `Anypair-Headphones.exe` to a GitHub release tagged with that number, such as `v1.7`. Keep those file names: the apps look for them to update themselves. Add `Space-Pro.dmg` and `SpacePro.exe` too, which the builds also make: versions up to 1.6 look for those.

## Credits

The SOUNDPEATS commands were worked out by [OpenPeats](https://github.com/Wasabules/OpenPeats), [peats](https://github.com/hamidriaz1998/peats) and [PairFree](https://github.com/Omega-Destroyer/PairFree), then checked on a real Space Pro and C30. [Protocol.swift](mac/Protocol.swift) describes the ones used here.

For oraimo, they come from [oraimo-sound-desktop](https://github.com/0xKernelEclipse/oraimo-sound-desktop) and [OpenSound](https://github.com/Cliffe16/opensound), and the greeting the earbuds need first from [spacebuds-ctl](https://github.com/Desmond123-arch/spacebuds-ctl) and [OpenRCSP](https://github.com/JonyBepary/OpenRCSP-SDK). They were checked on real SpaceBuds Fit and are described in [JieLi.swift](mac/JieLi.swift). The commands for models with a Bluetrum chip, in [Bluetrum.swift](mac/Bluetrum.swift), come from [omarchy-oraimo-freepods](https://github.com/karem505/omarchy-oraimo-freepods), which recorded them from real FreePods 4, and from the sample code of the chip's maker. This app hasn't been tried on a real pair of those yet. The Windows app uses the same commands.

For Nothing and CMF, they come from [nada](https://github.com/chukfinley/nada), [nadamas](https://github.com/ezvk/nadamas), [something-x](https://github.com/SoaOaoS/something-x) and [omarchy-nothing-ear](https://github.com/r-witz/omarchy-nothing-ear), and from PairFree's notes and its users' recordings. They're described in [NothingEar.swift](mac/NothingEar.swift).

## License

[MIT](LICENSE): you can use, change and share the code, as long as you keep the notice. It was written for this app; the projects above are where the commands were learned.

This is an unofficial app. It isn't made or endorsed by SOUNDPEATS, oraimo, Nothing or any other headphone brand.
