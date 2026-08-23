Option Explicit

Dim fileSystem, shell, scriptDirectory, powerShellPath, command

Set fileSystem = CreateObject("Scripting.FileSystemObject")
Set shell = CreateObject("WScript.Shell")

scriptDirectory = fileSystem.GetParentFolderName(WScript.ScriptFullName)
powerShellPath = shell.ExpandEnvironmentStrings("%SystemRoot%") & _
    "\System32\WindowsPowerShell\v1.0\powershell.exe"

command = Quote(powerShellPath) & _
    " -NoProfile -NonInteractive -WindowStyle Hidden" & _
    " -File " & Quote(scriptDirectory & "\WallpaperRotator.ps1") & _
    " -ConfigPath " & Quote(scriptDirectory & "\config.json")

' Window style 0 hides the console. Waiting keeps the scheduled task attached
' to the rotator so Task Scheduler can report and stop it as one running task.
shell.Run command, 0, True

Function Quote(value)
    Quote = Chr(34) & value & Chr(34)
End Function
