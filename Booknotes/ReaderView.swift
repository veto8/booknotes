import SwiftUI
import WebKit

private struct WebPage: UIViewRepresentable {
    let webView: WKWebView

    func makeUIView(context: Context) -> WKWebView { webView }
    func updateUIView(_ view: WKWebView, context: Context) {}
}

struct ReaderView: View {
    var model: LibraryModel
    var book: Book
    var startCfi: String?
    var onLibrary: () -> Void
    var onAllNotes: () -> Void
    var onBack: (() -> Void)?
    @State private var reader: ReaderController? = nil

    var body: some View {
        ZStack {
            model.settings.theme.background.ignoresSafeArea()
            if let reader {
                ReaderPage(model: model, reader: reader, onLibrary: onLibrary, onAllNotes: onAllNotes, onBack: onBack)
            }
        }
        .toolbar(.hidden, for: .navigationBar)
        .onAppear { if reader == nil { reader = ReaderController(model: model, book: book, startCfi: startCfi) } }
        .onDisappear {
            reader?.close()
            reader = nil
        }
    }
}

private struct ReaderPage: View {
    var model: LibraryModel
    @Bindable var reader: ReaderController
    var onLibrary: () -> Void
    var onAllNotes: () -> Void
    var onBack: (() -> Void)?
    @State private var leftOpen = false
    @State private var rightOpen = false
    @State private var showNotes = false

    var body: some View {
        DrawerHost(leftOpen: $leftOpen, rightOpen: $rightOpen) {
            page
        } left: {
            navigation
        } right: {
            SettingsPanel(settings: model.settings, onStyleChange: reader.applyStyle, onClose: { rightOpen = false }) {
                if !reader.notes.isEmpty {
                    SettingsSection(title: "Notes", detail: "Sends all notes from this book to another app.") {
                        Button("Share all notes") { SharedText.notes(savedNotes) }
                            .buttonStyle(.bordered).frame(maxWidth: .infinity)
                    }
                }
            }
        }
        .onChange(of: reader.menuRequested) { _, requested in
            guard requested else { return }
            reader.menuRequested = false
            leftOpen = true
        }
        .sheet(isPresented: $showNotes) { bookNotes }
        .sheet(item: $reader.draft) { draft in
            NoteEditor(
                quote: draft.quote, existing: draft.existing,
                onSave: { reader.saveNote(draft, text: $0) },
                onShare: { text in
                    guard var note = draft.existing else { return }
                    note.text = text
                    SharedText.note(reader.book, note)
                },
                onDelete: { if let note = draft.existing { reader.deleteNote(note) } }
            )
        }
        .alert("The book cannot be opened", isPresented: .init(get: { reader.error != nil }, set: { _ in })) {
            Button("OK", action: onLibrary)
        } message: {
            Text(reader.error ?? "")
        }
    }

    private var savedNotes: [SavedNote] { model.savedNotes.filter { $0.book.id == reader.book.id } }

    private var page: some View {
        ZStack(alignment: .top) {
            model.settings.theme.background.ignoresSafeArea()
            WebPage(webView: reader.webView)
            HStack {
                if reader.imageShown {
                    Spacer()
                    pageButton("xmark", "Close picture", reader.closeImage)
                } else {
                    pageButton("line.3.horizontal", "Menu") { leftOpen = true }
                    Spacer()
                    pageButton("ellipsis", "Settings") { rightOpen = true }.rotationEffect(.degrees(90))
                }
            }
        }
    }

    private func pageButton(_ icon: String, _ label: String, _ action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: icon)
                .foregroundStyle(model.settings.theme.text)
                .frame(width: 48, height: 32)
                .background(model.settings.theme.background.opacity(0.8))
                .contentShape(Rectangle())
        }
        .accessibilityLabel(label)
    }

    private var navigation: some View {
        VStack(alignment: .leading, spacing: 0) {
            if let onBack { DrawerItem(label: "← Back", action: onBack) }
            DrawerItem(label: "← Other books", action: onLibrary)
            Text(reader.book.title).font(.title3.bold()).lineLimit(2).padding(20)
            Divider()
            DrawerItem(label: "Notes in this book") {
                leftOpen = false
                showNotes = true
            }
            DrawerItem(label: "All my notes", action: onAllNotes)
            Divider()
            if reader.contents.isEmpty { Text("This book has no chapter list.").padding(20) }
            ScrollViewReader { scroll in
                ScrollView {
                    LazyVStack(alignment: .leading, spacing: 0) {
                        ForEach(reader.contents) { entry in
                            DrawerItem(label: entry.label, selected: entry.id == currentEntry) {
                                leftOpen = false
                                reader.goTo(entry.href)
                            }
                            .disabled(entry.href.isEmpty)
                            .padding(.leading, CGFloat(entry.level) * 16)
                        }
                    }
                }
                .onAppear { if let currentEntry { scroll.scrollTo(currentEntry, anchor: .center) } }
            }
        }
    }

    private var currentEntry: UUID? { reader.contents.first { $0.label == reader.chapter }?.id }

    private var bookNotes: some View {
        NavigationStack {
            List(savedNotes) { saved in
                Button {
                    showNotes = false
                    reader.goTo(saved.note.cfi)
                } label: { NoteText(note: saved.note) }
                .buttonStyle(.plain)
                .swipeActions {
                    Button("Share") { SharedText.note(saved.book, saved.note) }.tint(.blue)
                    Button("Edit") {
                        showNotes = false
                        reader.edit(saved.note)
                    }
                }
            }
            .overlay { if savedNotes.isEmpty { Text("Select text in the book and tap Note.").padding() } }
            .navigationTitle("Notes in this book")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Close") { showNotes = false } }
                if !savedNotes.isEmpty {
                    ToolbarItem(placement: .primaryAction) { Button("Share all") { SharedText.notes(savedNotes) } }
                }
            }
        }
    }
}
