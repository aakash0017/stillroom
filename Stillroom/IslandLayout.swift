import Foundation

// All panel frames use AppKit screen coordinates (including negative display origins).
struct IslandLayout: Equatable {
    let cap: CGRect
    let tray: CGRect
    let cameraWidth: CGFloat
    let slots: Int
    var notched: Bool { cameraWidth > 0 }
    var side: CGFloat { (cap.width - cameraWidth)/2 }

    init(frame:CGRect, menuHeight:CGFloat, safeTop:CGFloat, leftEnd:CGFloat?, rightStart:CGFloat?, count:Int) {
        let cutout = safeTop > 0
        let left = leftEnd ?? (frame.midX - 100)
        let right = rightStart ?? (frame.midX + 100)
        let measured = right-left
        let valid = (80...400).contains(measured) && left >= frame.minX && right <= frame.maxX
        cameraWidth = cutout ? (valid ? measured : 200) : 0
        let center = cutout && valid ? (left+right)/2 : frame.midX
        // Measure the camera gap separately. Both wings stay inside the top strip.
        let height = cutout ? safeTop : (menuHeight > 0 ? menuHeight : 24)
        let width:CGFloat = cameraWidth + (cutout ? 88 : 106)
        cap = CGRect(x:center-width/2,y:frame.maxY-height,width:width,height:height)
        let available = 2*min(center-frame.minX, frame.maxX-center)-20
        let maximum = max(0,Int((available-264)/42))
        let n = min(max(0,count),12,maximum)
        slots = n
        let wide = min(available,max(width+32,264+CGFloat(n)*42))
        tray = CGRect(x:center-wide/2,y:cap.minY-64,width:wide,height:64)
    }
}

// Leaving the notch for the tray is one continuous interaction.
struct IslandState {
    var expanded = false
    var pinned = false
    var overCap = false
    var overTray = false
    var canClose:Bool { !overCap && !overTray && !pinned }
    mutating func togglePin() {
        pinned.toggle()
        expanded = pinned
    }
    mutating func dismiss() {
        expanded = false
        pinned = false
        overTray = false
    }
}
