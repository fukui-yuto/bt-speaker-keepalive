' Run a console program with no window.
' Task Scheduler and the shortcuts start this through wscript.exe instead of starting
' powershell.exe directly: with "-WindowStyle Hidden" alone, the default terminal
' still shows a window for a moment.
' Usage: wscript.exe //B //Nologo run-hidden.vbs <exe> <args...>
' Every argument is quoted (inner quotes doubled), so spaces and empty arguments survive.
' Waits for the program and returns its exit code.
' Keep this file ASCII only: VBScript reads it as ANSI.
Option Explicit
Dim sh, i, cmd
Set sh = CreateObject("WScript.Shell")
cmd = ""
For i = 0 To WScript.Arguments.Count - 1
  cmd = cmd & Chr(34) & Replace(WScript.Arguments(i), Chr(34), "\" & Chr(34)) & Chr(34) & " "
Next
WScript.Quit sh.Run(cmd, 0, True)
