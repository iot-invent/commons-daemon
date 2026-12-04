# IoT Invent fork of Apache Commons Daemon

The fork provides `prunsrv.exe` as the Windows service of the rtlscloud Edge/Hub and of the
CrossTalk Agent. It replaces the install4j service and, for CrossTalk, the second JVM of the
application starter.

## Branches

| Branch   | Content                                                               |
|----------|-----------------------------------------------------------------------|
| `master` | Mirror of `apache/commons-daemon` `master`, no own commits.           |
| `iot`    | `master` plus the IoT Invent changes. Releases are built from here.   |

Update from Apache: `git fetch upstream`, fast-forward `master` to `upstream/master`, then
merge `master` into `iot`. A fix that is not IoT-specific goes to Apache as a pull request
from a branch of `master`.

## Changes against Apache

All in `src/native/windows`, marked with `IoT Invent` in the source.

- **Program update** (`processUpdate()` in `apps/prunsrv/prunsrv.c`): before the JVM is
  created (`--StartMode=jvm`), an `update.jar` in the StartPath is renamed to
  `update.applying.jar`, run with `<JavaHome>\bin\java.exe -jar update.applying.jar` and
  deleted. The application's jars are not locked at this point, so the package can replace
  them.
- **One-time script** (`processRunOnce()` in `apps/prunsrv/prunsrv.c`): after the update, a
  `runonce.bat` in the StartPath is renamed to `runonce.applying.bat`, run with
  `cmd.exe /d /c` under the service account and deleted. Exit code is logged only.
- **`--RestartDelay <ms>`** (`apxServiceSetRestartDelay()` in `src/service.c`): `//IS//` and
  `//US//` set the recovery actions of the service, restart after `<ms>` on a failure or a
  non-zero exit code. procrun does not report `SERVICE_STOPPED` when the JVM exits with a
  non-zero code, so `System.exit(n)` with n > 0 restarts the service and applies a pending
  update. Exit code 0 stops the service.

The application side: download the package as `update.jar` into the working directory, then
`System.exit(n)` with n > 0 (rtlscloud 150, CrossTalk 1).

## Build

On Windows, from the repository root:

    build-iot.cmd                 :: every product, for x64, x86 and arm64
    build-iot.cmd -Arch x64       :: one architecture, or a list: -Arch x64,x86
    build-iot.cmd -Clean

The script installs missing tools with winget (Visual Studio Build Tools with the C++
workload, Temurin JDK for `jni.h`) and writes `dist\<arch>\prunsrv.exe` and `prunmgr.exe`
with their SHA-256, the whole output goes to `build-iot.log`. `-NoInstall` fails instead of
installing.

Every product of `products/` builds under its own name and with its own icons, e.g.
`dist\crosstalk-agent\<arch>\crosstalk-agent.exe` (prunsrv) and `crosstalk-agentw.exe`
(prunmgr), see [products/README.md](products/README.md). `-Product crosstalk-agent` builds one
product, or a list. The icons replace the procrun icons for that build only, the sources stay
unchanged. `-Product none` builds the plain `dist\<arch>\prunsrv.exe` and `prunmgr.exe`,
`-IconDir <dir>` the same with the three icons of another directory.
