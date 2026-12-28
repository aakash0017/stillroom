import Foundation

/// Pins start in a paged row. A pin moved above the row remembers its position
/// as a fraction of the display so it stays reachable on other screens.
struct PinLayout {
    static let step: CGFloat = 100
    let size: CGSize
    let capacity: Int
    let rowY: CGFloat
    let firstX: CGFloat
    let page: Int
    let lastPage: Int
    let row: [String]
    let points: [String:CGPoint]
    private let cells: [CGPoint]

    init(size:CGSize, ids availableIDs:[String], prefs:Preferences, page requested:Int) {
        self.size = size
        // While dragging, the list of installed apps stays fixed and only the
        // proposed order changes. Lay out the preview in that proposed order.
        let availableIDs = Set(availableIDs)
        let ids = prefs.pins.filter { availableIDs.contains($0) }
        let edge = max(34,size.width*0.067)
        let startX = edge + 32
        let width = size.width - 2*edge
        let bottom = size.height - max(70,size.height*0.098) - 41
        let count = max(1,Int((width-90)/Self.step))
        capacity = count
        rowY = bottom

        // Keep the top controls, date, time and caption clear.
        var available = [CGPoint]()
        for y in stride(from:bottom-Self.step,through:142,by:-Self.step) {
            for x in stride(from:startX,through:size.width-edge,by:Self.step) {
                if x < size.width*0.47 && y < size.height*0.70 { continue }
                available.append(CGPoint(x:x,y:y))
            }
        }
        cells = available
        var positions = [String:CGPoint]()
        for id in ids {
            guard let saved = prefs.pinPositions?[id], !available.isEmpty else { continue }
            let target = CGPoint(x:saved.x*size.width,y:saved.y*size.height)
            if let i = available.indices.min(by:{ available[$0].distance(to:target) < available[$1].distance(to:target) }) {
                positions[id] = available.remove(at:i)
            }
        }
        let remaining = ids.filter { positions[$0] == nil }
        row = remaining
        let last = max(0,(remaining.count-1)/count)
        let current = min(max(0,requested),last)
        lastPage = last
        page = current
        let x = startX + (last > 0 ? 38 : 0)
        firstX = x
        for (i,id) in remaining.dropFirst(current*count).prefix(count).enumerated() {
            positions[id] = CGPoint(x:x+CGFloat(i)*Self.step,y:bottom)
        }
        points = positions
    }

    func moved(_ id:String, to point:CGPoint, in prefs:Preferences) -> Preferences {
        guard points[id] != nil, prefs.pins.contains(id) else { return prefs }
        if point.y >= rowY - Self.step/2 || cells.isEmpty {
            let column = max(0,min(Int(((point.x-firstX)/Self.step).rounded()),capacity-1))
            return inserted(id,at:page*capacity+column,in:prefs)
        }
        let occupied = points.filter { $0.key != id && $0.value.y != rowY }.values
        guard let nearest = cells.filter({ !occupied.contains($0) })
            .min(by:{ $0.distance(to:point) < $1.distance(to:point) }) else { return prefs }
        var next = prefs
        var positions = prefs.pinPositions ?? [:]
        positions[id] = CGPoint(x:nearest.x/size.width,y:nearest.y/size.height)
        next.pinPositions = positions
        return next
    }

    func inserted(_ id:String,at index:Int,in prefs:Preferences) -> Preferences {
        guard prefs.pins.contains(id) else { return prefs }
        let others = row.filter { $0 != id }
        let slot = min(max(0,index),others.count)
        guard row.firstIndex(of:id) != slot else { return prefs }
        var next = prefs
        next.removePin(id)
        let dest = slot == others.count ? next.pins.endIndex : next.pins.firstIndex(of:others[slot]) ?? next.pins.endIndex
        next.pins.insert(id,at:dest)
        return next
    }
}

private extension CGPoint {
    func distance(to other:CGPoint) -> CGFloat { hypot(x-other.x,y-other.y) }
}
