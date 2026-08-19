# Wallpaper Rotator

A small, dependency-free PowerShell wallpaper rotator for Windows 11 virtual desktops. It rotates ordinary static **Picture** backgrounds instead of enabling Windows' built-in slideshow.

## Why this exists

Windows 11 supports a different Picture on each virtual desktop, but its built-in Slideshow background is not supported when multiple virtual desktops are in use. Windows can also restore a desktop's previously saved Picture when you switch to it.

Wallpaper Rotator keeps one selected image as the desired Picture. Every rotation interval it chooses another image. Between rotations it checks the active desktop; if switching desktops restored a different image, it reapplies the desired Picture. It never creates, switches, enumerates, or modifies virtual desktops.

## API choice

The script uses the documented Unicode `SystemParametersInfo` API with `SPI_SETDESKWALLPAPER`, `SPIF_UPDATEINIFILE`, and `SPIF_SENDWININICHANGE`.

Windows also provides the newer documented `IDesktopWallpaper` COM interface (Windows 8 and later). That interface is useful for per-monitor wallpaper, positioning, and Windows slideshow control, but it does not expose Windows 11 virtual desktops. This project does not need its extra complexity and deliberately does not call its slideshow methods. `SystemParametersInfo` is the smaller, long-supported API for setting one ordinary Picture and notifying the shell.

There is no documented API for setting the wallpaper of every inactive Windows 11 virtual desktop. Some projects use private shell COM interfaces for that, but those interfaces change between Windows builds. This project avoids them. Its two-second active-desktop check is the minimum workaround: inactive desktops are brought into sync shortly after they become active.

Official references:

- [SystemParametersInfoW](https://learn.microsoft.com/windows/win32/api/winuser/nf-winuser-systemparametersinfow)
- [IDesktopWallpaper](https://learn.microsoft.com/windows/win32/api/shobjidl_core/nn-shobjidl_core-idesktopwallpaper)
- [IDesktopWallpaper::SetWallpaper](https://learn.microsoft.com/windows/win32/api/shobjidl_core/nf-shobjidl_core-idesktopwallpaper-setwallpaper)
- [Microsoft Support: desktop backgrounds and multiple desktops](https://support.microsoft.com/windows/change-the-desktop-background-in-windows)

## Requirements

- Windows 11
- Windows PowerShell 5.1 or PowerShell 7
- A folder containing `.jpg`, `.jpeg`, `.png`, and/or `.webp` images

Windows must have a codec capable of using a given format as wallpaper. JPG, JPEG, and PNG are supported on normal Windows 11 installations. WEBP files are offered to Windows directly and are skipped with an error if the installed Windows build/codecs reject them.

## Configure and run

1. Copy `config.sample.json` to `config.json`.
2. Edit `ImageFolder`. Environment variables such as `%USERPROFILE%` are supported. Relative paths are resolved relative to the config file.
3. Test one change:

   ```powershell
   .\WallpaperRotator.ps1 -Once
   ```

4. Run continuously:

   ```powershell
   .\WallpaperRotator.ps1
   ```

If script execution is blocked, run this once for the downloaded/local script:

```powershell
Unblock-File .\WallpaperRotator.ps1
```

The interval defaults to 15 minutes. `DesktopCheckSeconds` controls how quickly a restored per-desktop wallpaper is corrected; it does not choose a new image. Errors are deduplicated during a run and written to `%LOCALAPPDATA%\WallpaperRotator\errors.log` by default. Successful rotations are intentionally not logged.

## Start automatically at login

Task Scheduler is preferred because it can run the script without a visible console.

1. Open **Task Scheduler** and choose **Create Task** (not Basic Task).
2. **General**: name it `Wallpaper Rotator`, select **Run only when user is logged on**, and leave **Run with highest privileges** cleared.
3. **Triggers**: add **At log on** for your user.
4. **Actions**: add **Start a program**.
   - Program/script: `powershell.exe`
   - Arguments (replace both paths):

     ```text
     -NoProfile -NonInteractive -WindowStyle Hidden -File "C:\path\to\WallpaperRotator.ps1" -ConfigPath "C:\path\to\config.json"
     ```

5. **Conditions**: if desired, clear **Start the task only if the computer is on AC power**.
6. **Settings**: select **Do not start a new instance** when the task is already running.
7. Save the task, then right-click it and choose **Run** to test it.

PowerShell 7 users can substitute the full path to `pwsh.exe`. The task must run in the signed-in user's interactive session; a SYSTEM task cannot reliably change that user's wallpaper.

## Configuration

| Setting | Default | Meaning |
|---|---:|---|
| `ImageFolder` | required | Folder containing wallpaper images |
| `IntervalMinutes` | `15` | Time between newly selected images |
| `DesktopCheckSeconds` | `2` | Delay before correcting a wallpaper restored by a desktop switch |
| `IncludeSubfolders` | `false` | Search recursively |
| `ErrorLogPath` | local app data | Useful, deduplicated error log |

Immediate repeats are avoided when at least two usable files exist. The last successfully selected image is remembered across restarts in `%LOCALAPPDATA%\WallpaperRotator\state.json`.

## Validation

The script was parsed and run with Windows PowerShell 5.1 on Windows 11 build 26100.9168. A real `-Once` call successfully changed the Picture, the prior wallpaper was then restored, and the missing-folder path was verified to exit with status 1 and one useful log entry. PowerShell 7 uses the same .NET P/Invoke surface, but was not installed in the validation environment.

The validation session exposed only one virtual desktop. Microsoft documents that Picture state is per desktop and Slideshow is unsupported with multiple desktops; the active-desktop reconciliation design follows that documented behavior. A two-desktop verification is straightforward: give the desktops different Pictures, start the rotator, switch between them, and confirm that each restored Picture is replaced by the rotator's current image within `DesktopCheckSeconds`.

## Limitations

- An inactive virtual desktop is not modified. It is synchronized after it becomes active, normally within `DesktopCheckSeconds`.
- A brief flash of that desktop's previously saved wallpaper may be visible during a switch.
- With multiple monitors, the same Picture is applied using the current Windows picture-fit setting. Independent per-monitor rotation is intentionally out of scope.
- Windows codec support determines whether WEBP can be used directly. The script does not convert images or install codecs.
- Group Policy, accessibility settings, or wallpaper-management software can block or overwrite wallpaper changes; the script records the resulting error but does not fight system policy.
