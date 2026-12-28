import SwiftUI
import AppKit

private struct NoteSearch: NSViewRepresentable {
    @Binding var query:String
    final class Coordinator: NSObject, NSSearchFieldDelegate {
        var query:Binding<String>
        init(_ query:Binding<String>) { self.query = query }
        func controlTextDidChange(_ notification:Notification) {
            if let field = notification.object as? NSSearchField { query.wrappedValue = field.stringValue }
        }
        func searchFieldDidEndSearching(_ sender:NSSearchField) {
            if sender.stringValue.isEmpty { query.wrappedValue = "" }
        }
    }
    func makeCoordinator() -> Coordinator { Coordinator($query) }
    func makeNSView(context:Context) -> NSSearchField {
        let field = NSSearchField()
        field.placeholderString = "Search notes"
        field.setAccessibilityLabel("Search notes")
        field.delegate = context.coordinator
        field.maximumRecents = 0
        field.sendsSearchStringImmediately = true
        field.setContentHuggingPriority(.defaultLow,for:.horizontal)
        field.setContentCompressionResistancePriority(.defaultLow,for:.horizontal)
        return field
    }
    func updateNSView(_ field:NSSearchField,context:Context) {
        context.coordinator.query = $query
        if field.stringValue != query { field.stringValue = query }
    }
}

struct Notes: View {
    @ObservedObject var book:Notebook
    let prefs:Preferences
    @State private var deleting:UUID?

    var body:some View {
        HStack(spacing:0) {
            VStack(spacing:10) {
                HStack(spacing:8) {
                    NoteSearch(query:$book.query).frame(height:26)
                    Button { book.create() } label: {
                        Image(systemName:"plus").font(.system(size:15,weight:.medium))
                            .frame(width:26,height:26).contentShape(Rectangle())
                    }.buttonStyle(.borderless).help("New note  ⌘N").accessibilityLabel("New note")
                        .disabled(!book.available)
                }.padding(.horizontal,14).padding(.top,16)
                noteList
            }.frame(width:234)
            Divider()
            if let note = book.selected {
                VStack(spacing:12) {
                    HStack {
                        if let issue = book.saveIssue {
                            Text("Couldn’t save changes").foregroundStyle(.red).help(issue)
                            Button("Retry") { book.flush() }
                        }
                        Spacer()
                        let count = note.text.split(whereSeparator:\.isWhitespace).count
                        Text(count == 1 ? "1 word":"\(count) words").font(.caption).foregroundStyle(.secondary)
                        Button("Delete",role:.destructive) { deleting = note.id }
                            .confirmationDialog("Delete this note?",isPresented:Binding(get:{deleting != nil},set:{if !$0 { deleting = nil }}),presenting:deleting) { id in
                                Button("Delete note",role:.destructive) { book.remove(id) }
                            }
                    }.frame(height:26)
                    NoteEditor(book:book,note:note,prefs:prefs)
                }.padding(.horizontal,20).padding(.vertical,16).frame(maxWidth:.infinity,maxHeight:.infinity)
            } else {
                Text(book.available ? "Press ⌘N to write a note." : "Notes are unavailable.")
                    .foregroundStyle(.secondary).frame(maxWidth:.infinity,maxHeight:.infinity)
            }
        }
    }

    private var noteList:some View {
        let items = book.matches
        return ScrollViewReader { proxy in
            List(selection:Binding<UUID?>(get:{ book.selectedID },set:{ if let id = $0 { book.select(id) } })) {
                ForEach(items) { note in
                    VStack(alignment:.leading,spacing:5) {
                        Text(note.title).font(.body).lineLimit(1)
                        Text(note.updated.formatted(date:.abbreviated,time:.omitted))
                            .font(.caption).foregroundStyle(.secondary)
                    }.frame(maxWidth:.infinity,alignment:.leading).padding(.vertical,8)
                        .contentShape(Rectangle()).tag(note.id).id(note.id)
                }
            }.listStyle(.sidebar).scrollContentBackground(.hidden)
                .overlay {
                    if !book.query.isEmpty && items.isEmpty {
                        Text("No matching notes").foregroundStyle(.secondary)
                            .frame(maxHeight:.infinity,alignment:.top).padding(.top,14)
                    }
                }
                .onChange(of:book.selectedID) {
                    if let id = book.composeID { proxy.scrollTo(id,anchor:.top) }
                }
        }
    }
}

// Keep one native editor attached. Replacing it on each click can lose focus
// and leave the previous text view sending edits to a different selection.
struct NoteEditor: NSViewRepresentable {
    let book:Notebook
    let note:Note
    let prefs:Preferences

    @MainActor final class Coordinator:NSObject,NSTextViewDelegate {
        let book:Notebook
        var id:UUID?
        var style:Style?
        let undo = UndoManager()
        init(_ book:Notebook) { self.book = book }
        func undoManager(for view:NSTextView) -> UndoManager? { undo }
        func textDidChange(_ notification:Notification) {
            guard let id, let editor = notification.object as? NSTextView else { return }
            book.edit(id,text:editor.string)
        }
    }
    struct Style:Equatable {
        let face:String
        let size,spacing:Double
        let theme:Look
    }
    @Environment(\.colorScheme) var colorScheme
    func makeCoordinator() -> Coordinator { Coordinator(book) }
    func makeNSView(context:Context) -> NSScrollView {
        let scroll = NSTextView.scrollableTextView()
        let editor = scroll.documentView as! NSTextView
        scroll.drawsBackground = false
        scroll.autohidesScrollers = true
        editor.drawsBackground = false
        editor.textContainerInset = NSSize(width:0,height:4)
        editor.isRichText = false
        editor.importsGraphics = false
        editor.isAutomaticSpellingCorrectionEnabled = false
        editor.allowsUndo = true
        editor.delegate = context.coordinator
        editor.setAccessibilityLabel("Note text")
        return scroll
    }
    func updateNSView(_ scroll:NSScrollView,context:Context) {
        guard let editor = scroll.documentView as? NSTextView else { return }
        let coordinator = context.coordinator
        let changed = coordinator.id != note.id
        let style = Style(face:prefs.face,size:prefs.typeSize,spacing:prefs.spacing,theme:colorScheme == .dark ? .night : .linen)
        guard changed || coordinator.style != style else { return }
        let selection = editor.selectedRange()
        if changed {
            editor.breakUndoCoalescing()
            coordinator.id = nil
            coordinator.undo.removeAllActions()
            editor.string = note.text
            coordinator.id = note.id
        }
        let base = NSFont.systemFont(ofSize:style.size)
        let design:NSFontDescriptor.SystemDesign = style.face == "Serif" ? .serif : style.face == "Mono" ? .monospaced : .default
        let font = base.fontDescriptor.withDesign(design).flatMap { NSFont(descriptor:$0,size:style.size) } ?? base
        let paragraph = NSMutableParagraphStyle()
        paragraph.lineSpacing = style.spacing
        let color = NSColor(style.theme.ink)
        let attributes:[NSAttributedString.Key:Any] = [.font:font,.foregroundColor:color,.paragraphStyle:paragraph]
        editor.textStorage?.setAttributes(attributes,range:NSRange(location:0,length:editor.textStorage?.length ?? 0))
        editor.defaultParagraphStyle = paragraph
        editor.typingAttributes = attributes
        editor.insertionPointColor = color
        coordinator.style = style
        if changed {
            editor.setSelectedRange(NSRange(location:0,length:0))
            editor.scrollToBeginningOfDocument(nil)
            if note.id == book.composeID {
                DispatchQueue.main.async { [weak editor,weak coordinator] in
                    guard let editor, coordinator?.id == note.id else { return }
                    editor.window?.makeFirstResponder(editor)
                }
            }
        } else { editor.setSelectedRange(selection) }
    }
}
