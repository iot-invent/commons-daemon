@echo off
rem SPDX-License-Identifier: Apache-2.0
rem Builds prunsrv.exe and prunmgr.exe of the IoT Invent fork, see build-iot.ps1.
rem   build-iot.cmd               x64
rem   build-iot.cmd -Arch arm64
rem   build-iot.cmd -Clean
powershell.exe -NoProfile -ExecutionPolicy Bypass -File "%~dp0build-iot.ps1" %*
exit /b %ERRORLEVEL%
