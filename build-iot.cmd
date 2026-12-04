@echo off
rem SPDX-License-Identifier: Apache-2.0
rem Builds prunsrv.exe and prunmgr.exe of the IoT Invent fork, see build-iot.ps1.
rem   build-iot.cmd               every product, for x64, x86 and arm64
rem   build-iot.cmd -Arch arm64
rem   build-iot.cmd -Clean
rem   build-iot.cmd -Product crosstalk-agent   (or a list, none builds plain prunsrv/prunmgr)
powershell.exe -NoProfile -ExecutionPolicy Bypass -File "%~dp0build-iot.ps1" %*
exit /b %ERRORLEVEL%
