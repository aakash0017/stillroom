import Foundation

extension Look {
    var defaultLevels:DisplayLevels {
        switch self {
        case .linen: return DisplayLevels()
        case .pine: return DisplayLevels(dim:0.13,warmth:0.08,contrast:1.04)
        case .graphite: return DisplayLevels(dim:0.18,warmth:0,contrast:1.14)
        case .night: return DisplayLevels(dim:0.54,warmth:0.72,contrast:1)
        }
    }

    // Shape each theme's white point independently of the warmth control.
    var whitePoint:SIMD3<Double> {
        switch self {
        case .linen: return SIMD3(1,1,1)
        case .pine: return SIMD3(0.885,1,0.925)
        case .graphite: return SIMD3(0.95,0.975,1)
        case .night: return SIMD3(1,0.985,0.92)
        }
    }
}

struct DisplayProfile:Equatable {
    let look:Look
    let levels:DisplayLevels
    let grayscale:Bool

    // Share the same channel gains between the display, preview and fallback.
    var gains:SIMD3<Double> {
        let base = look.whitePoint
        var result = SIMD3<Double>(repeating:0)
        for i in 0..<3 {
            result[i] = base[i] * Double(Ramp.adjust(1,channel:i,dim:levels.dim,warmth:levels.warmth,contrast:1))
        }
        return result
    }

    func curves(from original:[[Float]]) -> [[Float]] {
        let factors = gains
        return original.enumerated().map { index, channel in
            channel.map { sample in
                let value = (Double(sample)-0.5)*levels.contrast+0.5
                return Float(min(1,max(0,value))*factors[index])
            }
        }
    }

    // Some displays accept a write but leave their curves unchanged. Allow
    // for driver quantization and check several points across each channel.
    static func matches(_ actual:[[Float]], _ expected:[[Float]]) -> Bool {
        guard actual.count == 3,expected.count == 3 else { return false }
        return zip(actual,expected).allSatisfy { measured, requested in
            guard measured.count > 1,requested.count > 1 else { return false }
            return (0...8).allSatisfy { i in
                abs(measured[(measured.count-1)*i/8] - requested[(requested.count-1)*i/8]) < 0.012
            }
        }
    }
}
