[![Play the 38-second Stillroom launch film with sound and optional English captions](media/stillroom-film.jpg)](https://aakash0017.github.io/stillroom/#play)

# Stillroom for Mac

Stillroom gives your Mac a quiet desktop with a daily wallpaper, pinned apps and a local notebook. The sidebar has Home (⌘1), Notes (⌘3) and Settings (⌘4 or ⌘,). The app grid remains available with ⌘2 or from Search.

## Install

**0.7.7** runs on macOS 14 or newer. Quit any earlier Stillroom build before switching. Open the DMG and drag **Stillroom** to **Applications**, or build from source using the instructions below. The app includes its own display restoration helper. On first launch, this version carries over your existing preferences, pins and notes.

## Daily desktop

Home shows a daily illustration and its matching fact as soon as you open Stillroom. They change together at local midnight, even if you leave Stillroom running. The sequence repeats every 30 days. Relaunching or waking the Mac selects the current day.

The illustrations were generated with OpenAI’s image model. SwiftUI draws moving elements separately over each image while Stillroom is active. The macOS wallpaper underneath is a matching still. The app needs no network access to choose, display or animate a scene. Hover over a caption to see the source. The [reading notes](Stillroom/Sources.md) include all 30 facts and references.

In **Settings → Theme**, choose **Daily collection** under **Wallpaper**. Click **Next wallpaper** to skip ahead by one picture and fact. The rotation continues from that choice at midnight. You can also choose a fixed wallpaper, turn motion off or hide the daily fact. Reduce Motion and Low Power Mode pause the effects. To see the artwork in color, clear the grayscale option in Theme.

## One Start button

Click **Start** below the clock or press **⇧⌘D** in Stillroom. Use a regular window outside macOS full screen. Start expands the desktop, reveals your shortcuts, requests a matching Mac wallpaper, applies display colors and grayscale across apps, and requests Dock auto-hide. Reduce Motion skips the animated transition.

To end a session, open the gear and choose **Theme → Restore Mac appearance**. **⇧⌘0**, Escape on Home, the leaf menu, closing the window and quitting also end a session. Your pins and preferences stay on this Mac. **Settings → Theme → Start when Stillroom opens** enables automatic startup. It is off by default.

Settings opens to **Theme**. Choose Linen for a warm paper tint, Pine for a soft green tint, Graphite for cooler grays or Night for a dim amber tint. Before Start, the preview shows the effect. During a session, choosing a theme changes the output colors across apps immediately. Scheduled changes use the same display settings. Your macOS appearance and physical backlight stay as they were.

Each theme remembers its own brightness, warmth and contrast. Brightness scales the display output from 55% to 100%. The reset button restores those three settings for the selected theme. **Grayscale across apps** stays the same when you switch themes. If an older version had custom display levels, Stillroom carries them over to the active theme.

## Lock the Mac

After Start, click the padlock beside Search on Home or choose **Lock Screen** from Stillroom’s leaf menu while using another app. The wallpaper fades in across connected displays and macOS takes over to lock the Mac. Reduce Motion skips the fade. Only macOS handles Touch ID and password entry. Home fades back in after unlock.

Keep **Settings → Theme → Match the Mac wallpaper** on for the same artwork behind the system clock. Stillroom sets a still image on the active Space of each display. The Mac decides how that image appears when locked. The physical Lock key and **Control–Command–Q** still lock immediately through macOS. They skip Stillroom’s outgoing animation. Screen savers and the startup login screen keep their own settings.

Stillroom’s Lock button calls an optional macOS login interface that may change with OS updates. If the request fails, the transition disappears and Stillroom suggests the system shortcut.

## Search and pin apps

Press **⌘Space** or click the magnifying glass on Home. Use **⌘J** in Stillroom as a fallback. Type a name, move through results with the arrow keys and press Return to open. Clicking an app row also launches it directly. Escape, a click outside the panel, or a switch to another app or Space closes search. The outside click still reaches its destination. Pinning an app does not launch it. Click a pin or press **⌘P** to pin or unpin the selected app without opening it. Pinned apps appear on the desktop after Start.

Drag an icon along the bottom row to reorder it or drag it up onto the wallpaper. A dashed outline shows where the icon will land. Stillroom saves the arrangement locally and fits it to each display. Drag a shortcut back down or right-click it and choose **Return to row**. **Return all to row** gathers all the icons. Right-click a pin to move it one place left or right or unpin it. Use the arrows to see additional pages.

To use ⌘Space, free it first by turning off **Show Spotlight search** in **System Settings → Keyboard → Keyboard Shortcuts → Spotlight**. Return to Stillroom and choose **Retry ⌘Space** if needed. Re-enable the macOS shortcut there to return it to Spotlight. Stillroom checks for an existing assignment before registering. **Settings → Keyboard** controls registration and reports conflicts. If macOS or another app reserves ⌘Space, ⌘J and the magnifying glass still open Stillroom search. Closing Stillroom releases ⌘Space. The app does not alter Spotlight's interface, change its keyboard preferences or record other keystrokes.

## Desktop behavior

The app sets the wallpaper on the current desktop of each connected display through [NSWorkspace](https://developer.apple.com/documentation/appkit/nsworkspace/setdesktopimageurl(_:for:options:)). It saves the original file reference and options locally before making the change. Home controls sit over Finder icons. Your files remain in place. The app keeps the same panels during normal Space switches. After a switch settles, it checks the active desktop and applies the current artwork if needed. It checks again when you lock. Dock preferences stay unchanged during a swipe.

Restore changes the wallpaper back only if the Mac still reports a Stillroom image. If the previous Space or a disconnected screen is unavailable during Restore, return to it with Stillroom open and the session stopped to let it recover the image. Dynamic wallpapers, rotating collections and screen savers can have extra state that the image file alone cannot reproduce.

Auto-hide may reveal the Dock at the screen edge. If macOS denies an adjustment, check **Theme** for the fallback status. The app can still hide the Dock while active. Stillroom builds each tint from the original red, green and blue display curves and checks the result after applying it. Restore and Quit restore the saved curves. Display support can vary. If a display rejects the curves, Stillroom uses a click-through tint for brightness and color and reports that contrast is unavailable. Grayscale uses a separate service.

## Display hardware

**Settings → Theme → Display hardware** shows the display driver controls that macOS exposes. Backlight adjusts the actual display brightness, independently of the software Brightness slider. The buttons change it in five-point increments. For a compatible display, the rate selector lists modes with the same logical and physical pixel dimensions. An unconfirmed change reverts after 12 seconds. This Mac reported only 60 Hz at its current resolution. Dithering and uniformity correction were read-only on this Mac. A display that lacks a supported backlight interface can still use software dimming. There is no external DDC/CI implementation.

**Restore hardware and Dock** requests the settings recorded before the first change. Changes made in other apps during this time can also be reverted. **Restore Mac Appearance** includes these settings. The recovery helper saves their original values in memory and attempts to restore them on unexpected exit. Hardware and Dock controls use optional macOS interfaces and can be unavailable after OS updates.

## Notes

Open **Notes** and select **+** beside the search field or press **⌘N**. Type or paste text into the editor. The first nonempty line becomes the title. Click anywhere in a note’s row to select it. The search field matches text anywhere in your notes. **Settings → Theme → Note text** controls the typeface, size and line spacing.

## Local data and network boundaries

While the launcher is open, temporary mouse-down listeners dismiss it on outside clicks. They do not record events and are removed on dismissal. The app and its helper use macOS App Sandbox. The app requests the local macOS backlight service, com.apple.backlightd. This limited Mach service entitlement is used for hardware brightness. The app requests read and write access to the com.apple.coregraphics and com.apple.dock preference domains for session effects. The helper inherits the sandbox. Neither has network client or server permission. The app includes no remote browser, analytics, crash uploader, account, cloud sync or update checker. Other applications launched from Stillroom and macOS services have their own network policies.

Notes autosave to `Notes.json`. Preferences and pins live in `Settings.json`. The upgrade reads `Library.json` once and preserves the original file alongside any older documents. If your previous opening view is unavailable, Stillroom opens Home.

**Settings → About → Show folder in Finder** locates the data. The usual path is
`~/Library/Containers/local.stillroom.desk/Data/Library/Application Support/Stillroom/`.
Stillroom excludes this folder from automatic backups. For a manual backup, quit the app and copy the folder to a local drive. The distribution ZIP contains no personal data.

## Compatibility

Stillroom uses a desktop surface over Finder and requests supported display settings. It leaves Finder, the native Spotlight interface and other applications’ window frames in place. Optional hardware controls depend on private system interfaces, which may change in macOS updates. Dock auto-hide, global shortcut availability and display adjustments depend on the Mac and system preferences.

## Build locally

With Xcode and its command line tools installed, run the following from the repository root.

```sh
./Stillroom/test.sh
./Stillroom/build.sh
./Stillroom/dmg.sh
```

The default build targets this Mac’s architecture and signs locally with an ad hoc signature. It builds the helper, generates an icon, copies the artwork, checks the sandbox entitlements, then verifies signatures and the contents of the mounted disk image. The test suite checks 30 illustrations, 2,400 local date changes, pin placement and reordering, preference migration, display profiles and note storage. Run `./Stillroom/package.sh` for a ZIP that includes source and the built app.

## Developer distribution

A [Developer ID Application certificate](https://developer.apple.com/help/account/certificates/create-developer-id-certificates/) and its private key must be in your login Keychain. If you have multiple suitable identities, set `SIGN_IDENTITY` to the fingerprint of your chosen one. To sign the helper, application and disk image with secure timestamps, use the first command. For [Apple notarization](https://developer.apple.com/documentation/security/customizing-the-notarization-workflow), save credentials in Keychain using Apple’s interactive prompt, then use the last command. Only the notarization option uploads the signed disk image.

```sh
./Stillroom/release.sh --sign
xcrun notarytool store-credentials Stillroom
NOTARY_PROFILE=Stillroom ./Stillroom/release.sh --notarize
```

Keys, passwords, certificates, personal libraries and local build outputs belong outside source control.
