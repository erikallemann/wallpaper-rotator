# Wallpaper Rotator

A lightweight, dependency-free PowerShell wallpaper rotator for Windows 11 virtual desktops. It periodically selects an image and applies it as an ordinary static **Picture**, avoiding Windows' unsupported multi-desktop slideshow mode.

## Quickstart

Requirements: Windows 11, Windows PowerShell 5.1 or PowerShell 7, and a folder containing `.jpg`, `.jpeg`, `.png`, or `.webp` images.

1. Copy the sample configuration:

   ```powershell
   Copy-Item .\config.sample.json .\config.json
   ```

2. Set `ImageFolder` in `config.json`:

   ```json
   {
     "ImageFolder": "%USERPROFILE%\\Pictures\\Wallpapers",
     "IntervalMinutes": 15,
     "DesktopCheckSeconds": 2,
     "IncludeSubfolders": false,
     "ErrorLogPath": "%LOCALAPPDATA%\\WallpaperRotator\\errors.log"
   }
   ```

3. Change the wallpaper once and exit:

   ```powershell
   .\WallpaperRotator.ps1 -Once
   ```

4. Or run the continuous rotator in the current window:

   ```powershell
   .\WallpaperRotator.ps1
   ```

PowerShell parameters use one dash, so the option is `-Once`, not `--once`.

If script execution is blocked, unblock this local script once:

```powershell
Unblock-File .\WallpaperRotator.ps1
```

Errors are written to `%LOCALAPPDATA%\WallpaperRotator\errors.log` by default. Successful rotations are intentionally not logged.

## Task Scheduler

Task Scheduler is the recommended way to start the continuous rotator at login without a visible console window.

1. Open **Task Scheduler** and choose **Create Task**.
2. Under **General**:
   - Name the task `Wallpaper Rotator`.
   - Select **Run only when user is logged on**.
   - Leave **Run with highest privileges** cleared.
3. Under **Triggers**, add **At log on** for your user.
4. Under **Actions**, add **Start a program**:
   - Program/script: `wscript.exe`
   - Arguments, replacing the path:

     ```text
     //B //NoLogo "C:\path\to\RunWallpaperRotatorHidden.vbs"
     ```

5. Under **Conditions**, optionally clear **Start the task only if the computer is on AC power**.
6. Under **Settings**, select **Do not start a new instance**.
7. Save the task and choose **Run** to test it.

`RunWallpaperRotatorHidden.vbs` is a small Windows Script Host launcher that starts PowerShell with no console window and waits for it. Waiting keeps Task Scheduler attached to the long-running rotator, so task status and **End/Run** continue to work normally. The task must run in the signed-in user's interactive session; a SYSTEM task cannot reliably change that user's wallpaper.

### Control the scheduled rotator

Check its status:

```powershell
Get-ScheduledTask -TaskName "Wallpaper Rotator"
```

Stop and start it:

```powershell
Stop-ScheduledTask -TaskName "Wallpaper Rotator"
Start-ScheduledTask -TaskName "Wallpaper Rotator"
```

Restarting the task also forces an immediate new selection. This is the recommended way to force a rotation while the scheduled rotator is enabled.

Do not run a separate `-Once` process while the scheduled task is running. The continuous process keeps its selected image in memory and may reapply it after the one-shot process exits. Use `-Once` when the scheduled task is stopped, or restart the task to rotate immediately.

## Configuration and image changes

| Setting | Default | Meaning |
|---|---:|---|
| `ImageFolder` | required | Folder containing wallpaper images |
| `IntervalMinutes` | `15` | Minutes between new selections |
| `DesktopCheckSeconds` | `2` | Delay before correcting a wallpaper restored by a desktop switch |
| `IncludeSubfolders` | `false` | Search the image folder recursively |
| `ErrorLogPath` | local app data | Path for useful, deduplicated errors |

Environment variables such as `%USERPROFILE%` are supported in configured paths. Relative paths are resolved relative to `config.json`.

### Changing images

Image-folder contents are read dynamically; adding or removing image files does not require a restart.

- Added images become eligible at the next rotation.
- Removed images cannot be selected by later rotations.
- If the currently selected file is deleted, the rotator normally chooses a replacement within `DesktopCheckSeconds`.
- Unsupported extensions are ignored.
- If only one usable image remains, repeating it is unavoidable.

Windows must be able to use the format directly. JPG, JPEG, and PNG work on normal Windows 11 installations. WEBP is passed directly to Windows and depends on installed Windows codec support.

### Changing configuration

Configuration is read only when the process starts. After changing the wallpaper directory, interval, recursion setting, or log path, restart the scheduled task:

```powershell
Stop-ScheduledTask -TaskName "Wallpaper Rotator"
Start-ScheduledTask -TaskName "Wallpaper Rotator"
```

The restarted process reads the new configuration and immediately selects an image from the configured folder. Missing and empty folders are handled without crashing; the rotator records an error and periodically retries.

## Technical notes

### Windows behavior being worked around

Windows 11 supports different Picture backgrounds for different virtual desktops, but its built-in Slideshow background is not supported when multiple desktops are in use. Windows can also restore a desktop's previously saved Picture when switching to it.

Wallpaper Rotator keeps one selected image as its desired Picture. At each interval it selects another image at random while avoiding an immediate repeat when possible. Between rotations it checks the active desktop; if Windows restored a different image during a desktop switch, the script reapplies its desired Picture. It never creates, switches, enumerates, or modifies virtual desktops.

There is no documented API for setting the wallpaper of every inactive Windows 11 virtual desktop. The active-desktop check is the minimum workaround that avoids private shell interfaces: an inactive desktop is synchronized shortly after it becomes active.

### API choice

The script uses the documented Unicode `SystemParametersInfo` API with `SPI_SETDESKWALLPAPER`, `SPIF_UPDATEINIFILE`, and `SPIF_SENDWININICHANGE`.

Windows also provides the newer documented `IDesktopWallpaper` COM interface. It adds per-monitor positioning and Windows slideshow controls, but it does not expose Windows 11 virtual desktops. Since this project needs one ordinary Picture rather than per-monitor or slideshow behavior, `SystemParametersInfo` is smaller and easier to audit.

The script deliberately avoids undocumented virtual-desktop COM interfaces and direct modification of Windows' wallpaper cache or per-desktop registry internals.

Official references:

- [SystemParametersInfoW](https://learn.microsoft.com/windows/win32/api/winuser/nf-winuser-systemparametersinfow)
- [IDesktopWallpaper](https://learn.microsoft.com/windows/win32/api/shobjidl_core/nn-shobjidl_core-idesktopwallpaper)
- [IDesktopWallpaper::SetWallpaper](https://learn.microsoft.com/windows/win32/api/shobjidl_core/nf-shobjidl_core-idesktopwallpaper-setwallpaper)
- [Microsoft Support: desktop backgrounds and multiple desktops](https://support.microsoft.com/windows/change-the-desktop-background-in-windows)

### State and logging

The last successful image is stored in `%LOCALAPPDATA%\WallpaperRotator\state.json` to avoid an immediate repeat across restarts. Only useful errors are logged, and duplicate errors are suppressed during a run.

The scheduled task uses the built-in `wscript.exe` host and `RunWallpaperRotatorHidden.vbs` solely to suppress the otherwise persistent PowerShell console window. The wrapper launches the same auditable PowerShell script and adds no external dependency.

### Limitations

- An inactive virtual desktop is synchronized only after it becomes active, normally within `DesktopCheckSeconds`.
- A brief flash of that desktop's previous wallpaper may be visible during switching.
- The same Picture is applied to every monitor using the current Windows picture-fit setting; independent per-monitor rotation is out of scope.
- Group Policy, accessibility settings, or other wallpaper software can block or overwrite changes. The script reports the error but does not fight system policy.
- PowerShell 7 uses the same .NET P/Invoke surface, but the validation environment had only Windows PowerShell 5.1 installed.

### Validation

Validated on Windows 11 build 26100.9168 with Windows PowerShell 5.1: parsing, configuration loading, a real `-Once` wallpaper change, state persistence, and missing-folder failure handling. The validation session exposed only one virtual desktop; the multi-desktop reconciliation design follows Microsoft's documented per-desktop Picture behavior and slideshow limitation.
