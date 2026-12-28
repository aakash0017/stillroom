import SwiftUI
import CoreGraphics

struct Reader: View {
    @EnvironmentObject var d: Desk
    @State var search = ""
    @State var removal: Book?
    var body: some View {
        if let i = d.bookIndex, let pdf = d.pdf {
            HStack(spacing:0) {
                Reading(book:$d.library.books[i],pdf:pdf)
                if d.split { Divider(); Notes(compact:true).frame(width:255) }
            }
        } else {
            VStack(spacing:18) {
                HStack {
                    TextField("Find a PDF",text:$search).textFieldStyle(.roundedBorder)
                    Button("Import…") { d.importFile() }.buttonStyle(.borderedProminent)
                }
                if d.library.books.isEmpty {
                    Spacer()
                    ContentUnavailableView("Your offline library",systemImage:"books.vertical",description:Text("Import a PDF to keep a local copy. Text files open in Notes."))
                    Spacer()
                } else {
                    ScrollView {
                        ForEach(d.library.books.filter { search.isEmpty || $0.title.localizedCaseInsensitiveContains(search) }) { b in
                            HStack {
                                Button { d.open(b) } label: {
                                    Row(icon:"doc.richtext",title:b.title,detail:"Page \(b.page) of \(b.pages)  ·  \(b.bookmarks.count) bookmarks")
                                }.buttonStyle(.plain)
                                Button { removal = b } label: { Image(systemName:"trash") }.help("Remove local copy")
                            }.padding(12)
                            Divider()
                        }
                    }
                }
            }.padding(24)
            .confirmationDialog("Remove this local copy and its annotations?",isPresented:Binding(get:{removal != nil},set:{if !$0 { removal = nil }}),titleVisibility:.visible,presenting:removal) { b in
                Button("Remove",role:.destructive) { d.remove(b) }
            }
        }
    }
}
struct Reading: View {
    @EnvironmentObject var d: Desk
    @Binding var book: Book
    let pdf: CGPDFDocument
    var stride: Int { d.prefs.spread && !d.split ? 2:1 }
    var body: some View {
        VStack(spacing:12) {
            HStack {
                Button { d.closeBook() } label: { Image(systemName:"chevron.left") }.help("Back to library")
                Text(book.title).lineLimit(1).truncationMode(.middle)
                Spacer()
                Button { d.zoom = max(0.6,d.zoom-0.2) } label: { Image(systemName:"minus.magnifyingglass") }
                Button { d.zoom = min(4,d.zoom+0.2) } label: { Image(systemName:"plus.magnifyingglass") }
                Button { d.drawing.toggle() } label: { Image(systemName:d.drawing ? "pencil.circle.fill":"pencil.circle") }.help("Annotate")
                Button { d.split.toggle() } label: { Image(systemName:"rectangle.split.2x1") }.help("Side notes")
            }
            if d.drawing { Tools(undo:{ undo(book.page) }, enabled:!(book.marks[book.page] ?? []).isEmpty) }
            GeometryReader { box in
                ScrollView([.horizontal,.vertical]) {
                    HStack(spacing:8) {
                        ForEach(book.page..<min(book.pages+1,book.page+stride),id:\.self) { n in
                            if let p = pdf.page(at:n) {
                                let r = p.getBoxRect(.cropBox)
                                let rotated = p.rotationAngle % 180 != 0
                                let ratio = (rotated ? max(1,r.height)/max(1,r.width):max(1,r.width)/max(1,r.height))
                                let width = min(max(1,box.size.width-12)/CGFloat(stride),box.size.height*ratio)*d.zoom
                                ZStack {
                                    PDFSurface(page:p).id(n)
                                    if d.prefs.tinted { Color(hex:0xFFDA91).opacity(0.14).allowsHitTesting(false) }
                                    InkLayer(marks:Binding(get:{book.marks[n] ?? []},set:{book.marks[n] = $0})).allowsHitTesting(d.drawing)
                                }.frame(width:width,height:width/ratio).clipped()
                                .contextMenu { Button("Undo last stroke") { undo(n) } }
                            }
                        }
                    }.frame(minWidth:box.size.width,minHeight:box.size.height)
                }.id(book.page)
            }
            HStack {
                Button { d.turn(-stride) } label: { Image(systemName:"chevron.left") }.disabled(book.page <= 1)
                Slider(value:Binding(get:{Double(book.page)},set:{book.page = min(book.pages,Int($0)); d.save()}),in:1...Double(max(2,book.pages)),step:1).disabled(book.pages == 1)
                Text("\(book.page) / \(book.pages)").monospacedDigit()
                Button { d.turn(stride) } label: { Image(systemName:"chevron.right") }.disabled(book.page+stride > book.pages)
                Button {
                    if book.bookmarks.contains(book.page) { book.bookmarks.remove(book.page) }
                    else { book.bookmarks.insert(book.page) }; d.save()
                } label: { Image(systemName:book.bookmarks.contains(book.page) ? "bookmark.fill":"bookmark") }
                Menu("Saved") { ForEach(book.bookmarks.sorted(),id:\.self) { n in Button("Page \(n)") { book.page = n; d.save() } } }.fixedSize().disabled(book.bookmarks.isEmpty)
            }
        }.padding(14)
    }
    func undo(_ n:Int) {
        if !(book.marks[n] ?? []).isEmpty { book.marks[n]?.removeLast(); d.save() }
    }
}
struct PDFSurface: NSViewRepresentable {
    let page: CGPDFPage
    func makeNSView(context:Context) -> PageView { PageView() }
    func updateNSView(_ view:PageView,context:Context) { view.page = page; view.needsDisplay = true }
    final class PageView: NSView {
        var page: CGPDFPage?
        override func draw(_ dirtyRect:NSRect) {
            guard let ctx = NSGraphicsContext.current?.cgContext, let page else { return }
            ctx.setFillColor(NSColor.white.cgColor); ctx.fill(bounds)
            ctx.saveGState()
            ctx.concatenate(page.getDrawingTransform(.cropBox,rect:bounds,rotate:0,preserveAspectRatio:true))
            ctx.drawPDFPage(page); ctx.restoreGState()
        }
    }
}
struct Drawings: View {
    @EnvironmentObject var d: Desk
    @State var deleting = false
    var body: some View {
        VStack {
            HStack {
                Button("New page") { d.newSketch() }
                if let i = d.sketchIndex {
                    Menu("Pages") { ForEach(d.library.sketches) { item in Button(item.title) { d.sketchID = item.id } } }
                        .fixedSize()
                    TextField("Title",text:$d.library.sketches[i].title).textFieldStyle(.roundedBorder).onChange(of:d.library.sketches[i].title) { d.save() }
                    Button("Delete") { deleting = true }.confirmationDialog("Delete drawing?",isPresented:$deleting) {
                        Button("Delete drawing",role:.destructive) { d.library.sketches.remove(at:i); d.sketchID = d.library.sketches.first?.id; d.save() }
                    }
                }
            }
            if let i = d.sketchIndex {
                Tools(undo:{ if !d.library.sketches[i].marks.isEmpty { d.library.sketches[i].marks.removeLast(); d.save() } },enabled:!d.library.sketches[i].marks.isEmpty)
                InkLayer(marks:$d.library.sketches[i].marks).id(d.sketchID).aspectRatio(1.38,contentMode:.fit)
                    .background {
                        Canvas { ctx,size in
                            ctx.fill(Path(CGRect(origin:.zero,size:size)),with:.color(Color(hex:0xFCF9F1)))
                            for y in stride(from:22.0,to:size.height,by:22) {
                                if d.prefs.rule == "Dots" {
                                    for x in stride(from:22.0,to:size.width,by:22) { ctx.fill(Path(ellipseIn:CGRect(x:x,y:y,width:1.65,height:1.65)),with:.color(.gray.opacity(0.4))) }
                                } else if d.prefs.rule == "Lines" {
                                    ctx.fill(Path(CGRect(x:0,y:y,width:size.width,height:0.65)),with:.color(.gray.opacity(0.32)))
                                }
                            }
                        }
                    }.clipShape(RoundedRectangle(cornerRadius:8))
            } else { ContentUnavailableView("Start a drawing",systemImage:"pencil.and.scribble",description:Text("Choose New page to draw with a pen or highlighter.")) }
        }.padding(18)
    }
}
struct Tools: View {
    @EnvironmentObject var d: Desk
    let undo: ()->Void
    let enabled: Bool
    var body: some View {
        HStack {
            Picker("Ink",selection:$d.ink) { ForEach(["Graphite","Blue","Rust","Highlight"],id:\.self) { Text($0) } }.labelsHidden().frame(maxWidth:130)
            Slider(value:$d.library.prefs.penSize,in:1...10,step:1).frame(maxWidth:120)
            Button("Undo",action:undo).disabled(!enabled)
        }
    }
}
struct InkLayer: View {
    @EnvironmentObject var d: Desk
    @Binding var marks: [Mark]
    @State var current: Mark?
    var body: some View {
        GeometryReader { box in
            Canvas { ctx,size in
                for m in marks + [current].compactMap({ $0 }) {
                    let pts = m.points.map { CGPoint(x:$0.x*size.width,y:$0.y*size.height) }
                    guard let first = pts.first else { continue }
                    var p = Path(); p.move(to:first)
                    for pt in pts.dropFirst() { p.addLine(to:pt) }
                    if pts.count == 1 { p.addLine(to:CGPoint(x:first.x+0.01,y:first.y)) }
                    let color: Color = m.color == "Highlight" ? .yellow.opacity(0.42) : m.color == "Blue" ? .blue : m.color == "Rust" ? Color(hex:0xAE481C) : Color(hex:0x262B29)
                    ctx.stroke(p,with:.color(color),style:StrokeStyle(lineWidth:m.size*size.width/650,lineCap:.round,lineJoin:.round))
                }
            }.contentShape(Rectangle()).gesture(DragGesture(minimumDistance:0).onChanged { value in
                if current == nil { current = Mark(color:d.ink,size:d.prefs.penSize*(d.ink == "Highlight" ? 6:1)) }
                current?.points.append(CGPoint(x:value.location.x/max(1,box.size.width),y:value.location.y/max(1,box.size.height)))
            }.onEnded { _ in
                if let current { marks.append(current); d.save() }
                current = nil
            })
        }
    }
}
