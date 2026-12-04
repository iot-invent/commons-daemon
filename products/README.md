# Products

Each directory is a product that uses the service runner under its own name, built by
`build-iot.cmd` (all of them, the default) or `build-iot.cmd -Product <name>` (one, or a list):

| Directory         | Files                                          |
|-------------------|------------------------------------------------|
| `crosstalk-agent` | `crosstalk-agent.exe`, `crosstalk-agentw.exe`  |
| `rtlscloud-edge`  | `rtlscloud-edge.exe`, `rtlscloud-edgew.exe`    |

The output goes to `dist\<product>\<arch>\`. The first file is prunsrv, the service runner. The
second is prunmgr, the service manager: it opens the service named like its own file without
the `w`, so a product installs its service as `<name>`, a further instance as `<name>-<instance>`
with a copy `<name>-<instance>w.exe` of the manager.

A product directory holds:

- `product.psd1`: `Name`, the file name without `.exe`.
- `icon.svg`: the icon, viewBox `0 0 256 256`, with `<!--STATUS-->` where the state dot goes.
- `procrunw.ico`, `procrunr.ico`, `procruns.ico`: application icon, tray icon while the service
  runs (green dot) and while it is stopped (red dot). Built from `icon.svg` with
  `products/make-icons.py products/<product>` (needs `rsvg-convert`, so not on the Windows build
  machine) and committed.

A new product: a directory with `product.psd1` and `icon.svg`, then `make-icons.py`.
