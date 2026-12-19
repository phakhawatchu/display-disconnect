# Display Disconnect

Original Swift/AppKit menu-bar utility for an open-lid MacBook with a physical external display. No dependencies, login items, persistent automatic setting, brightness tricks, or permanent display configuration.

## Source workflow

This project uses Jujutsu (`jj`) with a colocated Git repository. For a fresh
Git clone, run `jj git init --colocate`, then `jj bookmark track main@origin`.
Use `jj status` and `jj diff` to review changes. To publish a completed change:

```sh
jj describe -m 'Describe the change'
jj bookmark set main -r @
jj git push --bookmark main
jj new
```

Keep generated app bundles and icon previews under the ignored `build/` directory.

## Build and run

Requires Xcode Command Line Tools. From this project:

```sh
sh build.sh
open 'build/Display Disconnect.app'
```

Delivered project directory: `/Users/phakh/Developers/personal/tools/display-disconnect`.
The signed runnable app is `/Users/phakh/Developers/personal/tools/display-disconnect/build/Display Disconnect.app`.
The signature is local ad-hoc signing, not Developer ID signing or notarization.

Click **◧** and enable **Automatic (this launch only)**. It starts off every launch. After a usable external remains stable for three seconds, the internal panel is disabled. A one-second topology poll restores it when no qualifying external remains. Sleep restores the panel; wake starts a fresh stabilization interval. Quit restores and verifies, and offers to keep recovery running if verification fails. A separate child process attempts restoration after an app crash. Nothing changes login settings.

## Recovery without the menu

Run this from Terminal (also works without the app running):

```sh
'build/Display Disconnect.app/Contents/MacOS/DisplayDisconnect' --restore
```

This pauses the running app's auto mode through a distributed notification and independently retries enable transactions. You can also open `display-disconnect://restore` from Spotlight or Terminal (`open 'display-disconnect://restore'`) after launching the app once to register its URL handler. Any URL on this scheme only restores. Open the lid first. If macOS rejects recovery, close/reopen the lid, then log out or restart; display changes use session scope. SIGKILL cannot run the app's quit handler, but the independent recovery child attempts restoration within two seconds. Killing both processes, WindowServer failure, or incompatible private APIs can defeat recovery.

## Safety and compatibility

The app dynamically resolves `CGSConfigureDisplayEnabled` and `CGSGetDisplayList` from SkyLight. These undocumented APIs can change; missing APIs, an unknown lid state, unrecognized physical monitor, mirroring, sleeping displays, or failed topology verification prevent disabling. There is no brightness fallback. Public Quartz topology must show the panel absent from the online list and inactive, while a qualifying external remains available. Restoration requires the panel online and active.

Physical qualification matches registry EDID manufacturer/product to an awake, active, non-mirrored Quartz screen of at least 640×480. Apple Silicon DisplayPort transport EDID and legacy IODisplayEDID are recognized. Drivers lacking this metadata fail conservatively. EDID matching is not a guarantee that a monitor is visible to the user (a monitor can stop displaying while still advertising a live connection); identical monitor identities and unusual virtual drivers are additional limits. Polling means restoration is not instantaneous.

The API signature and transaction approach were checked against [Quartz documentation](https://developer.apple.com/documentation/coregraphics) and [runtime API reports](https://github.com/yutianqi/ClamOpen); source here is original. Hardware behavior, rather than those reports, determines success.

## Diagnostics and guarded test

```sh
'build/Display Disconnect.app/Contents/MacOS/DisplayDisconnect' --status
'build/Display Disconnect.app/Contents/MacOS/DisplayDisconnect' --smoke-test
'build/Display Disconnect.app/Contents/MacOS/DisplayDisconnect' --test-policy
```

Run the smoke test with auto mode off and a visible usable external. It arms a separate ten-second restore process before attempting a two-second disconnect, checks topology, and restores immediately. It never enables auto mode.

`--test-policy` runs 19 deterministic simulated steps through the same policy used by the live controller. It verifies last-external removal restores immediately, reattachment waits three seconds before disconnecting again, a transient attachment cannot disable the panel, one remaining external does not trigger restore, and manual mode, sleep gating, wake stabilization and closed-lid behavior. This test passed without display API calls or enabling live automatic mode. It simulates topology and the effect of successful actions; it does not verify real unplug detection, EDID refresh, WindowServer transactions, or the sleep notification handlers.

## Verified on this machine

2026-12-19: Apple M1 Max, macOS 27.3 (26C62), lid open, physical Smart M70D external monitor. Swift 6.4.4 release build and ad-hoc signature verification passed. Outside the IDE sandbox, the guarded hardware test passed:

```text
Before:       online=[5, 1] builtin=[1] usablePhysicalExternal=[5]
Disconnected: online=[5]    builtin=[1] usablePhysicalExternal=[5]
Restored:     online=[5, 1] builtin=[1] usablePhysicalExternal=[5]
```

This proves Quartz topology disconnection and restoration, not electrical power measurements or a visual observation of panel darkness. The final app launched successfully with its recovery child, and the standalone restore command reported restoration verified; the test app was then closed. Sandbox-only reads returned empty display arrays, so hardware checks required execution outside that sandbox. Unplug/replug, sleep/wake, app crash recovery, URL recovery, mirroring, and missing-symbol behavior have not been exercised on hardware. No persistent automatic mode or login settings were enabled.

## App icon

The original laptop and external monitor artwork lives in `Scripts/generate-icon.swift`.
`sh build.sh` renders all ten standard iconset PNGs (16 through 1024 pixels),
encodes `Contents/Resources/AppIcon.icns`, sets `CFBundleIconFile` via the source
plist, and ad-hoc signs the completed bundle. No downloaded artwork or additional
dependencies are required. macOS AppKit rendering and `iconutil` need access to
system graphics services; restricted IDE sandboxes may require running the build
outside the sandbox.

Generated previews:

- `build/AppIcon-preview.png`: 1024-pixel artwork with transparency.
- `build/AppIcon-sizes.png`: actual 16, 32, 64, 128 and 256 pixel artwork on light and dark backgrounds.
- `build/AppIcon-resolved.png`: icon returned by macOS for the built app (verification output).

Bundle resolution can be checked without launching the app or touching displays:

```sh
xcrun swiftc -module-cache-path /tmp/display-disconnect-swift-cache Scripts/verify-icon.swift -o build/verify-icon -framework AppKit
build/verify-icon "$PWD/build/Display Disconnect.app" "$PWD/build/AppIcon-resolved.png"
codesign --verify --deep --strict --verbose=2 'build/Display Disconnect.app'
```

2026-12-19 icon verification: inspected the full-size artwork, the light/dark size
sheet, and the macOS-resolved bundle icon; both devices are recognizable at Finder
sizes. The bundled ICNS loads with ten representations, repeated PNG generation
produces the same SHA-256, plist validation passes, and strict signature verification
passes (local ad-hoc signature). Icon work did not change `Sources/main.swift`,
launch the app, or invoke display-control commands.

## License

Display Disconnect is licensed under the [MIT License](LICENSE).
