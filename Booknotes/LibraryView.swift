import SwiftUI
import UniformTypeIdentifiers

private enum Route: Hashable {
    case catalog, notes, friends, share
    case friend(Friend)
    case reader(bookId: String, cfi: String?)
}

struct RootView: View {
    @Bindable var model: LibraryModel
    @State private var path: [Route] = []

    var body: some View {
        NavigationStack(path: $path) {
            LibraryView(model: model) { path.append($0) }
                .navigationDestination(for: Route.self, destination: destination)
        }
        .preferredColorScheme(model.settings.theme.isDark ? .dark : .light)
        .onChange(of: model.openBookId) { _, id in
            guard let id else { return }
            model.openBookId = nil
            path = [.reader(bookId: id, cfi: nil)]
        }
        .alert("Booknotes", isPresented: .init(get: { model.message != nil }, set: { if !$0 { model.message = nil } })) {
            Button("OK") {}
        } message: {
            Text(model.message ?? "")
        }
    }

    @ViewBuilder
    private func destination(_ route: Route) -> some View {
        switch route {
        case .catalog: CatalogView(model: model)
        case .notes: NotesView(model: model) { path.append(.reader(bookId: $0.book, cfi: $0.cfi)) }
        case .friends:
            FriendsView(model: model, onOpen: { path.append(.friend($0)) }, onShare: { path.append(.share) })
        case .share: ShareLibraryView(model: model)
        case .friend(let friend): FriendLibraryView(model: model, friend: friend)
        case .reader(let bookId, let cfi):
            if let book = model.books.first(where: { $0.id == bookId }) {
                ReaderView(
                    model: model, book: book, startCfi: cfi,
                    onLibrary: {
                        model.sortBooks()
                        path = []
                    },
                    onAllNotes: { path = [.notes] },
                    onBack: path.count > 1 ? { _ = path.popLast() } : nil
                )
                .id(route)
            }
        }
    }
}

private struct LibraryView: View {
    var model: LibraryModel
    var go: (Route) -> Void
    @State private var search = ""
    @State private var leftOpen = false
    @State private var rightOpen = false
    @State private var importing = false
    @State private var bookToDelete: Book? = nil

    private var query: String { search.trimmingCharacters(in: .whitespaces) }
    private var books: [Book] {
        query.isEmpty ? model.books : model.books.filter {
            $0.title.localizedCaseInsensitiveContains(query) || $0.author.localizedCaseInsensitiveContains(query)
        }
    }
    private var friends: [Friend] {
        query.isEmpty ? [] : model.friends.filter { $0.name.localizedCaseInsensitiveContains(query) }
    }

    var body: some View {
        DrawerHost(leftOpen: $leftOpen, rightOpen: $rightOpen) {
            content
        } left: {
            navigation
        } right: {
            SettingsPanel(settings: model.settings, onClose: { rightOpen = false }) { EmptyView() }
        }
        .toolbar(.hidden, for: .navigationBar)
        .fileImporter(isPresented: $importing, allowedContentTypes: [.item]) { result in
            switch result {
            case .success(let url): model.importFile(url, openAfter: false)
            case .failure(let error): model.message = error.localizedDescription
            }
        }
        .alert("Delete book?", isPresented: .init(get: { bookToDelete != nil }, set: { if !$0 { bookToDelete = nil } }), presenting: bookToDelete) { book in
            Button("Delete", role: .destructive) { model.deleteBook(book) }
            Button("Cancel", role: .cancel) {}
        } message: { Text("“\($0.title)” will be deleted. Its notes stay in My notes.") }
    }

    private var content: some View {
        VStack(spacing: 0) {
            HStack {
                barButton("line.3.horizontal", "Menu") { leftOpen = true }
                Text("Booknotes").font(.title2.bold())
                Spacer()
                if model.importing { ProgressView() }
                barButton("ellipsis", "Settings") { rightOpen = true }.rotationEffect(.degrees(90))
            }
            .padding(.horizontal, 8)
            if model.books.isEmpty && model.friends.isEmpty {
                VStack(spacing: 16) {
                    Text("Open a book file, or get a free book from Gutenberg.").multilineTextAlignment(.center)
                    Button("Open file") { importing = true }.buttonStyle(.borderedProminent)
                    Button("Free books (Gutenberg)") { go(.catalog) }.buttonStyle(.bordered)
                }
                .padding(32)
                .frame(maxHeight: .infinity)
            } else {
                TextField("Search books or friends", text: $search)
                    .textFieldStyle(.roundedBorder).autocorrectionDisabled().padding(.horizontal, 16).padding(.vertical, 8)
                List {
                    ForEach(friends) { friend in
                        Button { go(.friend(friend)) } label: { FriendRow(friend: friend) }.buttonStyle(.plain)
                    }
                    ForEach(books) { book in
                        Button { go(.reader(bookId: book.id, cfi: nil)) } label: {
                            BookRow(book: book, cover: model.files.cover(book.id))
                        }
                        .buttonStyle(.plain)
                        .swipeActions { Button("Delete") { bookToDelete = book }.tint(.red) }
                    }
                }
                .listStyle(.plain)
            }
        }
    }

    private func barButton(_ icon: String, _ label: String, _ action: @escaping () -> Void) -> some View {
        Button(action: action) { Image(systemName: icon).font(.title3).frame(width: 44, height: 44) }
            .foregroundStyle(.primary)
            .accessibilityLabel(label)
    }

    private var navigation: some View {
        VStack(alignment: .leading, spacing: 0) {
            Text("Booknotes").font(.title2.bold()).padding(20)
            Divider()
            DrawerItem(label: "Library", selected: true) { leftOpen = false }
            DrawerItem(label: "My notes") { open(.notes) }
            DrawerItem(label: "Open file") {
                leftOpen = false
                importing = true
            }
            DrawerItem(label: "Free books (Gutenberg)") { open(.catalog) }
            DrawerItem(label: "Friends") { open(.friends) }
            DrawerItem(label: "Share my library") { open(.share) }
        }
    }

    private func open(_ route: Route) {
        leftOpen = false
        go(route)
    }
}

private struct BookRow: View {
    var book: Book
    var cover: URL

    var body: some View {
        HStack(spacing: 14) {
            Group {
                if let image = UIImage(contentsOfFile: cover.path) {
                    Image(uiImage: image).resizable().scaledToFill()
                } else {
                    Color(.secondarySystemBackground)
                }
            }
            .frame(width: 44, height: 64).clipped()
            VStack(alignment: .leading, spacing: 2) {
                Text(book.title).font(.headline).lineLimit(2)
                if !book.author.isEmpty { Text(book.author).font(.subheadline).foregroundStyle(.secondary).lineLimit(1) }
            }
            Spacer()
            if let position = book.position { Text("\(Int((position.fraction * 100).rounded())) %").font(.caption) }
        }
        .contentShape(Rectangle())
    }
}

private struct CatalogView: View {
    var model: LibraryModel
    @State private var query = ""

    var body: some View {
        List {
            ForEach(model.catalog) { item in
                HStack {
                    VStack(alignment: .leading, spacing: 2) {
                        Text(item.title).font(.headline).lineLimit(3)
                        Text([item.author, item.languages].filter { !$0.isEmpty }.joined(separator: " · "))
                            .font(.subheadline).foregroundStyle(.secondary)
                    }
                    Spacer()
                    if model.downloading.contains(item.id) {
                        ProgressView()
                    } else if model.hasBook(item) {
                        Text("In library").font(.caption)
                    } else {
                        Button("Get") { model.download(item) }.buttonStyle(.borderless)
                    }
                }
            }
            if model.searching {
                ProgressView().frame(maxWidth: .infinity)
            } else if model.catalogNext != nil {
                Button("More") { model.loadMore() }.frame(maxWidth: .infinity)
            } else if model.searched, model.catalog.isEmpty {
                Text("No books found.")
            }
        }
        .listStyle(.plain)
        .searchable(text: $query, placement: .navigationBarDrawer(displayMode: .always), prompt: "Title or author")
        .onSubmit(of: .search) { model.search(query) }
        .navigationTitle("Project Gutenberg")
        .navigationBarTitleDisplayMode(.inline)
    }
}
