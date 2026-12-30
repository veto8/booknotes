import SwiftUI

struct NoteText: View {
    var note: Note

    private var place: String {
        let date = Date(timeIntervalSince1970: Double(note.createdAt)).formatted(date: .abbreviated, time: .omitted)
        return [note.chapter, "\(Int((note.fraction * 100).rounded())) %", date].filter { !$0.isEmpty }.joined(separator: " · ")
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(place).font(.caption).foregroundStyle(.secondary)
            Text(note.quote).italic().lineLimit(4)
            if !note.text.isEmpty { Text(note.text) }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .contentShape(Rectangle())
    }
}

struct NoteEditor: View {
    var quote: String
    var existing: Note?
    var onSave: (String) -> Void
    var onShare: (String) -> Void
    var onDelete: () -> Void
    @Environment(\.dismiss) private var dismiss
    @State private var text: String
    @State private var confirmDelete = false

    init(
        quote: String, existing: Note?, onSave: @escaping (String) -> Void,
        onShare: @escaping (String) -> Void, onDelete: @escaping () -> Void
    ) {
        self.quote = quote
        self.existing = existing
        self.onSave = onSave
        self.onShare = onShare
        self.onDelete = onDelete
        _text = State(initialValue: existing?.text ?? "")
    }

    private var remark: String { text.trimmingCharacters(in: .whitespacesAndNewlines) }

    var body: some View {
        NavigationStack {
            Form {
                Section { Text(quote).italic().lineLimit(6) }
                Section("Your remark (optional)") { TextEditor(text: $text).frame(minHeight: 140) }
                if existing != nil {
                    Section {
                        Button("Share") { onShare(remark) }
                        Button("Delete", role: .destructive) { confirmDelete = true }
                    }
                }
            }
            .navigationTitle(existing == nil ? "New note" : "Note")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) { Button("Save") { onSave(remark) } }
            }
            .confirmationDialog("Delete this note?", isPresented: $confirmDelete, titleVisibility: .visible) {
                Button("Delete", role: .destructive, action: onDelete)
            } message: { Text("This cannot be undone.") }
        }
        .interactiveDismissDisabled(text != existing?.text ?? "")
    }
}

struct NotesView: View {
    var model: LibraryModel
    var onOpen: (Note) -> Void
    @State private var search = ""
    @State private var editMode = EditMode.inactive
    @State private var selected: Set<String> = []
    @State private var editing: SavedNote? = nil
    @State private var confirmDelete = false

    private var visible: [SavedNote] {
        model.savedNotes.filter { $0.contains(search.trimmingCharacters(in: .whitespaces)) }
    }
    private var chosen: [SavedNote] { model.savedNotes.filter { selected.contains($0.id) } }
    private var selecting: Bool { editMode == .active }
    private var bookIds: [String] {
        var known: Set<String> = []
        return visible.map(\.book.id).filter { known.insert($0).inserted }
    }

    var body: some View {
        List(selection: $selected) {
            ForEach(bookIds, id: \.self) { id in
                let notes = visible.filter { $0.book.id == id }
                Section {
                    ForEach(notes) { saved in row(saved) }
                } header: { header(notes[0], count: notes.count) }
            }
        }
        .overlay {
            if model.savedNotes.isEmpty {
                Text("No notes yet. Open a book, hold a word to select text, then tap Note.").padding(32)
            } else if visible.isEmpty {
                Text("No notes found.")
            }
        }
        .searchable(text: $search, prompt: "Search notes")
        .environment(\.editMode, $editMode)
        .navigationTitle(selecting ? "\(chosen.count) selected" : "My notes")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItemGroup(placement: .primaryAction) {
                if selecting {
                    Button("Select all") { selected.formUnion(visible.map(\.id)) }
                    Button("Cancel", action: stopSelecting)
                } else if !visible.isEmpty {
                    Button("Select") { editMode = .active }
                    Button("Share all") { SharedText.notes(visible) }
                }
            }
            if selecting {
                ToolbarItemGroup(placement: .bottomBar) {
                    Button("Delete", role: .destructive) { confirmDelete = true }.disabled(chosen.isEmpty)
                    Spacer()
                    Button("Share") {
                        SharedText.notes(chosen)
                        stopSelecting()
                    }.disabled(chosen.isEmpty)
                }
            }
        }
        .confirmationDialog(
            chosen.count == 1 ? "Delete this note?" : "Delete \(chosen.count) notes?",
            isPresented: $confirmDelete, titleVisibility: .visible
        ) {
            Button("Delete", role: .destructive) {
                model.deleteNotes(chosen.map(\.note))
                stopSelecting()
            }
        } message: { Text("This cannot be undone.") }
        .sheet(item: $editing) { saved in
            NoteEditor(
                quote: saved.note.quote, existing: saved.note,
                onSave: {
                    model.changeNote(saved.note, text: $0)
                    editing = nil
                },
                onShare: {
                    var note = saved.note
                    note.text = $0
                    SharedText.note(saved.book, note)
                },
                onDelete: {
                    model.deleteNotes([saved.note])
                    editing = nil
                }
            )
        }
    }

    private func stopSelecting() {
        editMode = .inactive
        selected = []
    }

    @ViewBuilder
    private func row(_ saved: SavedNote) -> some View {
        if selecting {
            NoteText(note: saved.note)
        } else {
            VStack(alignment: .trailing) {
                NoteText(note: saved.note)
                    .onTapGesture { if saved.inLibrary { onOpen(saved.note) } else { editing = saved } }
                HStack(spacing: 20) {
                    Button("Edit") { editing = saved }
                    Button("Share") { SharedText.note(saved.book, saved.note) }
                }
                .buttonStyle(.borderless)
            }
        }
    }

    private func header(_ saved: SavedNote, count: Int) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(saved.book.title).font(.headline).foregroundStyle(Color.accentColor)
            Text([saved.book.author, count == 1 ? "1 note" : "\(count) notes", saved.inLibrary ? "" : "book deleted"]
                .filter { !$0.isEmpty }.joined(separator: " · ")).font(.caption)
        }
        .textCase(nil)
    }
}
