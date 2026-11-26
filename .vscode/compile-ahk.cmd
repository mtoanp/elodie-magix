@echo off
setlocal

set "gui="
if /i "%~1"=="/gui" (
    set "gui=/gui"
    shift
)
if /i not "%~1"=="/in" exit /b 2
set "source=%~2"
shift
shift

rem Use the script's output and icon directives in place of the AHK++ arguments.
if /i "%~1"=="/out" (
    shift
    shift
)
if /i "%~1"=="/icon" (
    shift
    shift
)

set "base="
if /i "%~1"=="/bin" (
    set base=/bin "%~2"
    shift
    shift
)
set "compression="
if /i "%~1"=="/mpress" set "compression=/mpress %~2"

"%ProgramFiles%\AutoHotkey\Compiler\Ahk2Exe.exe" %gui% /in "%source%" %base% %compression%
exit /b %errorlevel%
