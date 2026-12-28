# Stillroom for Mac

Stillroom creates a quieter workspace on macOS. Start a session to see a borderless desktop, a clock, pinned applications and a compact launcher around the camera. Choose a daily illustration or a fixed background. The reader, notes, drawing tools, focus timer, app limits and music player all work with local data.

## Install

**0.7.1** runs on macOS 14 or newer. Quit any earlier Stillroom build before switching. Open the DMG and drag **Stillroom** to **Applications**, or build from source using the instructions below. The app includes its own display restoration helper. All versions use the same local library.

## Daily desktop

The collection starts on December 29, 2026. At each local midnight, the next illustration and a short fact appear together. The sequence repeats every 30 days. Relaunching or waking the Mac selects the current day. Before the first day, your previous landscape stays in place.

The illustrations were generated with OpenAI’s image model. SwiftUI draws moving elements separately over each image while Stillroom is active. The macOS wallpaper underneath is a matching still. The app needs no network access to choose, display or animate a scene. Hover over a caption to see the source. The [reading notes](Stillroom/Sources.md) include all 30 facts and references.

Use **Settings → Mac Desktop → Wallpaper** to switch scenes, turn motion off or hide the daily fact. Reduce Motion and Low Power Mode pause the effects. To see the artwork in color, clear the grayscale option in Mac Desktop.

## One Start button

Click **Start** below the clock or press **⇧⌘D** in Stillroom. Use a regular window outside macOS full screen. Start expands the desktop, reveals your shortcuts, requests a matching Mac wallpaper, applies display colors and grayscale across apps, and requests Dock auto-hide. Reduce Motion skips the animated transition.

The two inward arrows beside the gear restore your desktop. **⇧⌘0**, Escape on Home, the leaf menu, closing the window and quitting also end a session. Your pins and preferences stay on this Mac. **Settings → Mac Desktop → Start when Stillroom opens** enables automatic startup. It is off by default.

**Settings → Mac Desktop** has session controls for grayscale, dimming, warmth, contrast, Dock auto-hide and the wallpaper. The default display settings are 6% dimming, 34% warmth and 110% contrast. Changes to these controls persist for future sessions. **Settings → Workspace** can exempt selected apps from color adjustments. Start leaves app limits alone.

## Search and pin apps

Press **⌘Space** or click the magnifying glass on Home. Use **⌘J** in Stillroom as a fallback. Type a name, move through results with the arrow keys and press Return to open. Clicking an app row also launches it directly. Escape, a click outside the panel, or a switch to another app or Space closes search. The outside click still reaches its destination. Pinning an app does not launch it. Click a pin or press **⌘P** to pin or unpin the selected app without opening it. Pinned apps appear on the desktop after Start and come first on the island. Use the desktop arrows to see additional pages and right-click a shortcut to unpin it.

To use ⌘Space, free it first by turning off **Show Spotlight search** in **System Settings → Keyboard → Keyboard Shortcuts → Spotlight**. Return to Stillroom and choose **Retry ⌘Space** if needed. Re-enable the macOS shortcut there to return it to Spotlight. Stillroom checks for an existing assignment before registering. **Settings → Keyboard** controls registration and reports conflicts. If macOS or another app reserves ⌘Space, ⌘J and the magnifying glass still open Stillroom search. Closing Stillroom releases ⌘Space. The app does not alter Spotlight's interface, change its keyboard preferences or record other keystrokes.

## Desktop behavior

The app sets the wallpaper on the current desktop of each connected display through [NSWorkspace](https://developer.apple.com/documentation/appkit/nsworkspace/setdesktopimageurl(_:for:options:)). It saves the original file reference and options locally before making the change. Home controls sit over Finder icons. Your files remain in place. The app keeps the same panels during normal Space switches. It avoids writing wallpaper or Dock preferences on each swipe.

Restore changes the wallpaper back only if the Mac still reports a Stillroom image. If the previous Space or a disconnected screen is unavailable during Restore, return to it with Stillroom open and the session stopped to let it recover the image. Dynamic wallpapers, rotating collections and screen savers can have extra state that the image file alone cannot reproduce.

Auto-hide may reveal the Dock at the screen edge. If macOS denies an adjustment, check **Mac Desktop** for the fallback status. The app can still hide the Dock while active. Grayscale and display transfer tables depend on display support and other color tools. When a display rejects the color profile, Stillroom can use a click-through tint. Tint alone can dim and warm the screen but cannot remove color.

## Dynamic Island

The closed island fits inside the top strip. It leaves the camera gap clear and shows a short clock. Hover to read the full time. The same island panel follows app and Space changes using [AppKit window collection behavior](https://developer.apple.com/documentation/appkit/nswindow/collectionbehavior-swift.struct/canjoinallapplications). The island stays available while the Stillroom window is open, including during a session. It may cover nearby menu items. Switch it off in **Settings → Bars**.

The island stays compact by default. Click to expand, then move away or select a shortcut to collapse. **⌥⌘J** pins it open or releases it. Optional hover expansion is in **Settings → Bars**.

The leaf opens Home, the grid opens Apps, and the clock opens Focus. A green dot marks a running app. The sliders open **Bars** and the power symbol restores your desktop settings. Right-click an app in Apps and select **Pin to Home and Island**. Pinned apps come first, followed by running apps if enabled. Choose up to 12 shortcuts in **Bars**. The default is five.

## Hardware and workspace settings

**Settings → Hardware** shows the display driver controls that macOS exposes. Backlight adjusts the actual display brightness, independently of the software Dim slider. The buttons change it in five-point increments. For a compatible display, the rate selector lists modes with the same logical and physical pixel dimensions. An unconfirmed change reverts after 12 seconds. This Mac reported only 60 Hz at its current resolution. Dithering and uniformity correction were read-only on this Mac. A display that lacks a supported backlight interface can still use software dimming. There is no external DDC/CI implementation.

**Restore hardware and Dock** requests the settings recorded before the first change. Changes made in other apps during this time can also be reverted. **Restore Mac Appearance** includes these settings. The recovery helper saves their original values in memory and attempts to restore them on unexpected exit. Hardware and Dock controls use optional macOS interfaces and can be unavailable after OS updates.

**Settings → Workspace** lets you fill the screen, auto-hide the Dock and menu bar while Stillroom is active, control system output volume and choose apps that should retain their original colors. The volume change persists. Wi-Fi, Bluetooth, Focus and Notifications buttons open the corresponding macOS settings. The optional global shortcuts are off by default.

| Shortcut | Action |
| --- | --- |
| ⌃⌥H | Show Home |
| ⌃⌥0 | Restore Mac appearance |
| ⌃⌥[ or ⌃⌥] | Lower or raise the main display backlight |

## App limits

Open **Settings → App Limits**, add an application and choose a focus pause, daily minutes, a scheduled pause or any combination. Turn on **Pause selected apps** when ready. It is off by default. A schedule can cross midnight. Identical start and end hours pause the app all day. **Allow 5 min** temporarily suspends restrictions for the selected app.

These are voluntary limits. Stillroom checks the frontmost app while running, including launches from elsewhere on the Mac. It requests that macOS [hide the selected app](https://developer.apple.com/documentation/appkit/nsrunningapplication/hide%28%29) and shows a banner. Work stays open. Some apps resist hiding. Quitting Stillroom stops enforcement. There is no parental lock, website filter or process termination. Finder, System Settings, Activity Monitor and Stillroom are excluded. The daily counter uses foreground seconds, omits idle periods after two minutes and resets at local midnight. Remove a rule to remove its counter.

## Use the local workspace

| Area | What to do |
| --- | --- |
| Apps | Search installed applications. Right-click to prioritize an app in the launcher or hide it. The launcher asks before opening another app by default. |
| Library | Press ⌘O to import a local PDF. Open it to change pages, zoom, bookmark or mark up the page. The split button places a note alongside it. Settings → Reading controls two-page view, paper tint and resume behavior. |
| Notes | Press ⌘N to create a note. The first nonempty line becomes its title. TXT, Markdown and RTF import as plain text. Use Settings → Writing to adjust type and spacing. |
| Sketchbook | Start a page, select a pen or highlighter, and draw. Undo removes the last stroke. Choose blank, ruled or dotted pages in Writing. |
| Focus | Choose a duration and start or pause with ⇧⌘F. Configure in-app eye breaks, the completion sound and sidebar behavior in Settings → Focus. |
| Audio | Choose a local MP3, M4A, AIFF or WAV. Playback supports seeking, repeat and volume. |
| Appearance | Pick a theme, landscape and day/night hours. Home controls the clock, recent files and launcher. ⌘K opens quick settings. |

## Local data and network boundaries

While the launcher is open, temporary mouse-down listeners dismiss it on outside clicks. They do not record events and are removed on dismissal. The app and its helper use macOS App Sandbox. The signed app can read files you choose and request the local macOS backlight service, com.apple.backlightd. This limited Mach service entitlement is used for hardware brightness. The app requests read and write access to the com.apple.coregraphics and com.apple.dock preference domains for session effects. The helper inherits the sandbox. Neither has network client or server permission. The app includes no remote browser, analytics, crash uploader, account, cloud sync or update checker. Other applications launched from Stillroom and macOS services have their own network policies.

Use local source files outside cloud-managed folders. Opening a system file chooser or selecting a cloud placeholder could involve a separate macOS file provider. PDF links are inert. Imported PDFs are copied locally. Notes, reading progress, pen strokes, preferences and any enabled usage totals are saved in Library.json. Usage and App Limits are separate, opt-in settings. Usage counts time in Stillroom views. App Limits saves selected app identifiers, names, rules, any active passes and daily totals locally.

**Settings → Privacy → Show folder in Finder** locates the data. The usual path is
`~/Library/Containers/local.stillroom.desk/Data/Library/Application Support/Stillroom/`.
The library uses ordinary files and is excluded from automatic backup by the app. For a manual backup, quit the app and copy that folder to a local drive. Keep the JSON and PDFs together. The distribution ZIP contains no library data.

## Compatibility

Stillroom uses a desktop surface over Finder and requests supported display settings. It leaves Finder, the native Spotlight interface and other applications’ window frames in place. Optional hardware controls depend on private system interfaces, which may change in macOS updates. Dock auto-hide, global shortcut availability and display adjustments depend on the Mac and system preferences.

## Build locally

With Xcode and its command line tools installed, run the following from the repository root.

```sh
./Stillroom/test.sh
./Stillroom/build.sh
./Stillroom/dmg.sh
```

The default build targets this Mac’s architecture and signs locally with an ad hoc signature. It builds the helper, generates an icon, copies the artwork, checks the sandbox entitlements, then verifies signatures and the contents of the mounted disk image. The test suite checks 30 illustrations, 1,200 local date changes, notched and external displays, preference migration, app limits, display profiles and document storage. Run `./Stillroom/package.sh` for a ZIP that includes source and the built app.

## Developer distribution

A [Developer ID Application certificate](https://developer.apple.com/help/account/certificates/create-developer-id-certificates/) and its private key must be in your login Keychain. If you have multiple suitable identities, set `SIGN_IDENTITY` to the fingerprint of your chosen one. To sign the helper, application and disk image with secure timestamps, use the first command. For [Apple notarization](https://developer.apple.com/documentation/security/customizing-the-notarization-workflow), save credentials in Keychain using Apple’s interactive prompt, then use the last command. Only the notarization option uploads the signed disk image.

```sh
./Stillroom/release.sh --sign
xcrun notarytool store-credentials Stillroom
NOTARY_PROFILE=Stillroom ./Stillroom/release.sh --notarize
```

Keys, passwords, certificates, personal libraries and local build outputs belong outside source control.
