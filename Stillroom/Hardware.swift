import CoreGraphics
import Foundation
import IOKit

enum ScreenService {
    typealias Read = @convention(c) (UInt32,UnsafeMutablePointer<Float>) -> Int32
    typealias Write = @convention(c) (UInt32,Float) -> Int32
    typealias DockGet = @convention(c) () -> UInt8
    typealias DockSet = @convention(c) (UInt8) -> Void
    static let display = dlopen("/System/Library/PrivateFrameworks/DisplayServices.framework/DisplayServices",RTLD_LAZY)
    static let his = dlopen("/System/Library/Frameworks/ApplicationServices.framework/Frameworks/HIServices.framework/HIServices",RTLD_LAZY)
    static let read = display.flatMap { dlsym($0,"DisplayServicesGetBrightness") }.map { unsafeBitCast($0,to:Read.self) }
    static let write = display.flatMap { dlsym($0,"DisplayServicesSetBrightness") }.map { unsafeBitCast($0,to:Write.self) }
    static let dockGet = his.flatMap { dlsym($0,"CoreDockGetAutoHideEnabled") }.map { unsafeBitCast($0,to:DockGet.self) }
    static let dockSet = his.flatMap { dlsym($0,"CoreDockSetAutoHideEnabled") }.map { unsafeBitCast($0,to:DockSet.self) }
    static func brightness(_ id:UInt32) -> Float? {
        var level:Float = -1
        guard write != nil, read?(id,&level) == 0, (0...1).contains(level) else { return nil }
        return level
    }
    static func modes(_ id:UInt32) -> [CGDisplayMode] {
        guard let current = CGDisplayCopyDisplayMode(id),
              let all = CGDisplayCopyAllDisplayModes(id,[kCGDisplayShowDuplicateLowResolutionModes as String:true] as CFDictionary) as? [CGDisplayMode] else { return [] }
        var seen = Set<Int32>()
        return ([current] + all).filter { m in
            seen.insert(m.ioDisplayModeID).inserted && m.width == current.width && m.height == current.height &&
            m.pixelWidth == current.pixelWidth && m.pixelHeight == current.pixelHeight &&
            (m.ioDisplayModeID == current.ioDisplayModeID || (m.isUsableForDesktopGUI() && m.refreshRate >= 40))
        }.sorted { $0.refreshRate < $1.refreshRate }
    }
    static func mode(_ id:UInt32,_ value:Int32) -> Bool {
        guard let m = modes(id).first(where:{$0.ioDisplayModeID == value}) else { return false }
        return CGDisplaySetDisplayMode(id,m,nil) == .success
    }
    enum Feature:String,Codable,CaseIterable {
        case dither = "enableDither", uniformity = "uniformity2D"
    }
    // Ask for the current value again, never an inversion, when checking driver write support.
    static func writable(_ feature:Feature) -> Bool {
        var iterator:io_iterator_t = 0
        guard IOServiceGetMatchingServices(kIOMainPortDefault,IOServiceMatching("IOMobileFramebufferAP"),&iterator) == KERN_SUCCESS else {return false}
        defer { IOObjectRelease(iterator) }
        var found = false
        while true {
            let service = IOIteratorNext(iterator)
            if service == 0 { break }
            defer { IOObjectRelease(service) }
            let name = feature.rawValue as CFString
            guard let prior = IORegistryEntryCreateCFProperty(service,name,kCFAllocatorDefault,0)?.takeRetainedValue() as? Bool else { continue }
            guard IORegistryEntrySetCFProperty(service,name,prior ? kCFBooleanTrue:kCFBooleanFalse) == KERN_SUCCESS else { return false }
            found = true
        }
        return found
    }
    static func frames(_ feature:Feature, set:[UInt64:Bool]? = nil) -> [UInt64:Bool] {
        var iterator:io_iterator_t = 0
        guard IOServiceGetMatchingServices(kIOMainPortDefault,IOServiceMatching("IOMobileFramebufferAP"),&iterator) == KERN_SUCCESS else { return [:] }
        defer { IOObjectRelease(iterator) }
        var state = [UInt64:Bool]()
        while true {
            let service = IOIteratorNext(iterator)
            if service == 0 { break }
            defer { IOObjectRelease(service) }
            var key:UInt64 = 0
            guard IORegistryEntryGetRegistryEntryID(service,&key) == KERN_SUCCESS else { continue }
            let name = feature.rawValue as CFString
            if let value = set?[key] {
                _ = IORegistryEntrySetCFProperty(service,name,value ? kCFBooleanTrue:kCFBooleanFalse)
            }
            if let b = IORegistryEntryCreateCFProperty(service,name,kCFAllocatorDefault,0)?.takeRetainedValue() as? Bool {
                state[key] = b
            }
        }
        return state
    }
}

struct HardwareState: Codable {
    var lights:[UInt32:Float] = [:]
    var rates:[UInt32:Int32] = [:]
    var dock:UInt8?
    var flags:[ScreenService.Feature:[UInt64:Bool]] = [:]
    var empty:Bool { lights.isEmpty && rates.isEmpty && dock == nil && flags.isEmpty }
    @discardableResult func restore() -> Bool {
        var success = true
        for (id,rate) in rates where CGDisplayIsOnline(id) != 0 {
            if !ScreenService.mode(id,rate) { success = false }
        }
        for (id,value) in lights where CGDisplayIsOnline(id) != 0 {
            if ScreenService.write?(id,value) != 0 { success = false }
        }
        for (feature,initial) in flags {
            let current = ScreenService.frames(feature,set:initial)
            if initial.contains(where:{ current[$0.key] != nil && current[$0.key] != $0.value }) { success = false }
        }
        if let dock {
            ScreenService.dockSet?(dock)
            if ScreenService.dockGet?() != dock { success = false }
        }
        return success
    }
}

struct DeviceError: LocalizedError {
    let detail:String
    var errorDescription:String? { detail }
    init(_ detail:String) { self.detail = detail }
}
