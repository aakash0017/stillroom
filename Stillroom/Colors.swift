import Foundation
import CoreGraphics

struct ColorIssue: LocalizedError {
    var errorDescription: String? { "macOS could not apply this display adjustment." }
}

// Optional compatibility symbols. Never toggle gray unless its prior state can be read.
enum GrayMode {
    typealias Get = @convention(c) () -> Bool
    typealias SetGray = @convention(c) (Bool) -> Void
    static let get = dlsym(UnsafeMutableRawPointer(bitPattern:-2), "CGDisplayUsesForceToGray").map { unsafeBitCast($0,to:Get.self) }
    static let set = dlsym(UnsafeMutableRawPointer(bitPattern:-2), "CGDisplayForceToGray").map { unsafeBitCast($0,to:SetGray.self) }
}
struct Ramp: Codable {
    let id: UInt32
    let samples: [[Float]]
    init(_ id:UInt32) throws {
        let capacity = CGDisplayGammaTableCapacity(id)
        guard (2...65536).contains(capacity) else { throw ColorIssue() }
        var count:UInt32 = 0
        var r = [Float](repeating:0,count:Int(capacity)), g = r, b = r
        guard CGGetDisplayTransferByTable(id,capacity,&r,&g,&b,&count) == .success, count > 1 else { throw ColorIssue() }
        self.id = id
        samples = [r,g,b].map { Array($0.prefix(Int(count))) }
    }
    static func adjust(_ x:Float, channel:Int, dim:Double, warmth:Double, contrast:Double) -> Float {
        let shade = 1 - dim * 0.45
        let tint = 1 - [0.0,0.12,0.32][channel] * warmth
        let adjusted = (Double(x) - 0.5) * contrast + 0.5
        return Float(min(1,max(0,adjusted))*shade*tint)
    }
    func apply(_ adjusted:[[Float]]? = nil) -> Bool {
        // Passing no curves restores the exact pre-session calibration.
        let values = adjusted ?? samples
        guard values.count == 3, let n = values.first?.count, (2...65536).contains(n),
              values.allSatisfy({ $0.count == n }) else { return false }
        return CGSetDisplayTransferByTable(id,UInt32(n),values[0],values[1],values[2]) == .success
    }
}
struct Original: Codable {
    var ramps:[Ramp]
    var gray:Bool?
    func restore() {
        for r in ramps where CGDisplayIsOnline(r.id) != 0 { _ = r.apply() }
        if let gray { GrayMode.set?(gray) }
    }
}
