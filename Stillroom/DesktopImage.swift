import SwiftUI
import AppKit

typealias WallpaperOptions = [NSWorkspace.DesktopImageOptionKey:Any]

// Store only the local file reference and presentation options. Never replace the original file.
private struct WallpaperBackup: Codable, Equatable {
    let url: URL
    let scaling: Int?
    let clip: Bool?
    let fill: [CGFloat]?
    init(url:URL, options:WallpaperOptions) {
        self.url = url
        scaling = (options[.imageScaling] as? NSNumber)?.intValue
        clip = (options[.allowClipping] as? NSNumber)?.boolValue
        if let color = (options[.fillColor] as? NSColor)?.usingColorSpace(.sRGB) {
            fill = [color.redComponent,color.greenComponent,color.blueComponent]
        } else { fill = nil }
    }
    var options: WallpaperOptions {
        var result = WallpaperOptions()
        if let scaling { result[.imageScaling] = NSNumber(value:scaling) }
        if let clip { result[.allowClipping] = NSNumber(value:clip) }
        if let fill, fill.count == 3 { result[.fillColor] = NSColor(srgbRed:fill[0],green:fill[1],blue:fill[2],alpha:1) }
        return result
    }
}

@MainActor final class DesktopImages {
    var read: (NSScreen)->URL? = { NSWorkspace.shared.desktopImageURL(for:$0) }
    var options: (NSScreen)->WallpaperOptions = { NSWorkspace.shared.desktopImageOptions(for:$0) ?? [:] }
    var write: (URL,NSScreen,WallpaperOptions)throws->Void = { try NSWorkspace.shared.setDesktopImageURL($0,for:$1,options:$2) }
    private var applied = [CGDirectDisplayID:URL]()
    private var syncing = false
    private let fm = FileManager.default

    private func directory(for backup:WallpaperBackup,in root:URL) throws -> URL {
        try fm.createDirectory(at:root,withIntermediateDirectories:true)
        for dir in try fm.contentsOfDirectory(at:root,includingPropertiesForKeys:nil) {
            if let existing = try? self.backup(in:dir), existing == backup { return dir }
        }
        let directory = root.appendingPathComponent(UUID().uuidString,isDirectory:true)
        try fm.createDirectory(at:directory,withIntermediateDirectories:true)
        let data = try PropertyListEncoder().encode(backup)
        try data.write(to:directory.appendingPathComponent("Original.plist"),options:.atomic)
        return directory
    }
    private func backup(in directory:URL) throws -> WallpaperBackup {
        let data = try Data(contentsOf:directory.appendingPathComponent("Original.plist"))
        return try PropertyListDecoder().decode(WallpaperBackup.self,from:data)
    }
    private func picture(_ screen:NSScreen,scene:String,look:Look,dir:URL) throws -> URL {
        if let entry = DailyGallery.shared.entry(named:scene) {
            // Give macOS the same still used under the live desktop. This also
            // preserves the restoration record when the date changes during use.
            let url = dir.appendingPathComponent("Home-\(entry.scene).png")
            if !fm.fileExists(atPath:url.path) {
                try Data(contentsOf:DailyGallery.shared.url(for:entry)).write(to:url,options:.atomic)
            }
            return url
        }
        let size = screen.frame.size
        let scale = screen.backingScaleFactor
        let kind = ["Hills","Dunes","Plain"].contains(scene) ? scene:"Hills"
        let name = "Home-\(kind)-\(look.rawValue)-\(Int(size.width))x\(Int(size.height))@\(scale).png"
        let url = dir.appendingPathComponent(name)
        if !fm.fileExists(atPath:url.path) {
            let view = Landscape(scene:kind,look:look,arrival:1).frame(width:size.width,height:size.height)
            let renderer = ImageRenderer(content:view)
            renderer.scale = scale
            renderer.isOpaque = true
            guard let cg = renderer.cgImage,
                  let png = NSBitmapImageRep(cgImage:cg).representation(using:.png,properties:[:]) else { throw CocoaError(.fileWriteUnknown) }
            try png.write(to:url,options:.atomic)
        }
        return url
    }
    // A Space can have its own wallpaper. Apply only when starting or editing on this desktop.
    // A stored backup is used only when macOS still reports our image as the current one.
    func sync(root:URL,active:Bool,scene:String,look:Look,spaceChanged:Bool) -> String? {
        if syncing || (spaceChanged && active) { return nil }
        if !active && !fm.fileExists(atPath:root.path) { return nil }
        syncing = true
        defer { syncing = false; if !active { applied.removeAll() } }
        var issue:String?
        for screen in NSScreen.screens {
            guard let number = screen.deviceDescription[NSDeviceDescriptionKey("NSScreenNumber")] as? NSNumber,
                  let current = read(screen), current.isFileURL else {
                if active { issue = "The original wallpaper is unavailable. Only the desktop panels changed." }
                continue
            }
            let id = number.uint32Value
            let dir = current.deletingLastPathComponent()
            let own = dir.deletingLastPathComponent().standardizedFileURL.path == root.standardizedFileURL.path &&
                UUID(uuidString:dir.lastPathComponent) != nil && current.lastPathComponent.hasPrefix("Home-")
            do {
                if active {
                    if let prior = applied[id], prior.standardizedFileURL != current.standardizedFileURL && !own { continue }
                    let folder:URL
                    if own {
                        _ = try backup(in:dir)
                        folder = dir
                    } else {
                        let saved = WallpaperBackup(url:current,options:options(screen))
                        folder = try directory(for:saved,in:root)
                    }
                    let image = try picture(screen,scene:scene,look:look,dir:folder)
                    if current.standardizedFileURL != image.standardizedFileURL {
                        try write(image,screen,[.imageScaling:NSImageScaling.scaleProportionallyUpOrDown.rawValue,.allowClipping:true])
                    }
                    applied[id] = image
                } else if own {
                    let saved = try backup(in:dir)
                    guard saved.url.isFileURL else { throw CocoaError(.fileReadUnsupportedScheme) }
                    try write(saved.url,screen,saved.options)
                }
            } catch {
                issue = active ? "macOS could not switch this wallpaper. The desktop controls are still available." :
                    "macOS could not restore a wallpaper. Check System Settings → Wallpaper."
            }
        }
        return issue
    }
}

final class DesktopPanel: NSPanel {
    override var canBecomeKey:Bool { false }
    override var canBecomeMain:Bool { false }
    override func constrainFrameRect(_ frameRect:NSRect,to screen:NSScreen?) -> NSRect { frameRect }
    let display:UInt32
    let interactive:Bool
    var scene:String
    var look:Look
    init(screen:NSScreen,display:UInt32,desk:Desk) {
        self.display = display
        interactive = desk.quiet
        scene = desk.wallpaperScene
        look = desk.theme
        super.init(contentRect:screen.frame,styleMask:[.nonactivatingPanel,.borderless],backing:.buffered,defer:false)
        hidesOnDeactivate = false
        isOpaque = true
        backgroundColor = NSColor(look.base)
        level = .init(rawValue:Int(CGWindowLevelForKey(interactive ? .desktopIconWindow : .desktopWindow))+1)
        ignoresMouseEvents = !interactive
        isReleasedWhenClosed = false
        collectionBehavior = [.canJoinAllSpaces,.stationary,.ignoresCycle]
        hasShadow = false
        isMovable = false
        animationBehavior = .none
        if interactive {
            let host = NSHostingView(rootView:Home(desktop:true).environmentObject(desk).ignoresSafeArea())
            host.sizingOptions = []
            contentView = host
        } else {
            let host = NSHostingView(rootView:Wallpaper(scene:scene,look:look))
            host.sizingOptions = []
            contentView = host
        }
        setFrame(screen.frame,display:true)
    }
}

extension Desk {
    func syncDesktopImages(spaceChanged:Bool = false) {
        let active = quiet && prefs.nativeWallpaper != false
        guard let root = store?.root.appendingPathComponent("Desktop Images",isDirectory:true) else { return }
        let issue = desktopImages.sync(root:root,active:active,scene:wallpaperScene,look:theme,spaceChanged:spaceChanged)
        if issue != wallpaperIssue && !(spaceChanged && active) { wallpaperIssue = issue }
    }
    func updateWallpaper() {
        var next = [DesktopPanel]()
        if quiet || wallpaper {
            for screen in NSScreen.screens {
                guard let id = (screen.deviceDescription[NSDeviceDescriptionKey("NSScreenNumber")] as? NSNumber)?.uint32Value else { continue }
                if let panel = wallpaperWindows.first(where: { $0.display == id && $0.interactive == quiet && (quiet || ($0.scene == wallpaperScene && $0.look == theme)) }) {
                    if panel.frame != screen.frame { panel.setFrame(screen.frame,display:true) }
                    panel.scene = wallpaperScene
                    panel.look = theme
                    next.append(panel)
                } else {
                    let panel = DesktopPanel(screen:screen,display:id,desk:self)
                    panel.orderFrontRegardless()
                    next.append(panel)
                }
            }
        }
        syncDesktopImages()
        // Keep the old surface in place until the new one covers the entire display.
        for panel in wallpaperWindows where !next.contains(where:{ $0 === panel }) {
            panel.orderOut(nil)
            panel.contentView = nil
        }
        wallpaperWindows = next
    }
}
