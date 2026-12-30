import SwiftUI

struct FriendsView: View {
    var model: LibraryModel
    var onOpen: (Friend) -> Void
    var onShare: () -> Void
    @State private var scanning = false
    @State private var pasting = false
    @State private var text = ""

    var body: some View {
        List {
            Section {
                Button("Scan QR code") { scanning = true }
                Button("Paste invite") { pasting = true }
                Button("Show my own QR code", action: onShare)
            } footer: { Text("Add a friend with the QR code or the invite from their phone.") }
            Section("Friends") {
                if model.friends.isEmpty { Text("No friends yet.").foregroundStyle(.secondary) }
                ForEach(model.friends) { friend in
                    Button { onOpen(friend) } label: { FriendRow(friend: friend) }
                        .buttonStyle(.plain)
                        .swipeActions { Button("Remove", role: .destructive) { model.removeFriend(friend) } }
                }
            }
        }
        .navigationTitle("Friends")
        .navigationBarTitleDisplayMode(.inline)
        .sheet(isPresented: $scanning) {
            QRScanner {
                scanning = false
                model.addFriend($0)
            }
            .ignoresSafeArea()
        }
        .alert("Paste invite", isPresented: $pasting) {
            TextField("Message from your friend", text: $text)
            Button("Add") {
                model.addFriend(text)
                text = ""
            }
            Button("Cancel", role: .cancel) { text = "" }
        }
    }
}

struct FriendRow: View {
    var friend: Friend

    var body: some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(friend.name).font(.headline)
            Text("Shared library").font(.subheadline).foregroundStyle(.secondary)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .contentShape(Rectangle())
    }
}

struct FriendLibraryView: View {
    var model: LibraryModel
    var friend: Friend

    var body: some View {
        List(model.friendBooks ?? []) { book in
            HStack {
                VStack(alignment: .leading, spacing: 2) {
                    Text(book.title).font(.headline).lineLimit(3)
                    Text([book.author, book.size.formatted(.byteCount(style: .file))].filter { !$0.isEmpty }.joined(separator: " · "))
                        .font(.subheadline).foregroundStyle(.secondary)
                }
                Spacer()
                if let part = model.receiving[book.id] {
                    Text("\(Int(part * 100)) %").font(.caption)
                } else if model.books.contains(where: { $0.id == book.id }) {
                    Text("In library").font(.caption)
                } else {
                    Button("Get") { model.receiveBook(friend, book) }.buttonStyle(.borderless)
                }
            }
        }
        .overlay {
            if let error = model.friendError {
                VStack(spacing: 12) {
                    Text(error).multilineTextAlignment(.center)
                    Button("Try again") { Task { await model.loadFriendBooks(friend) } }
                }
                .padding(32)
            } else if model.friendBooks == nil {
                ProgressView()
            } else if model.friendBooks?.isEmpty == true {
                Text("\(friend.name) has not chosen any books to share yet.").padding(32)
            }
        }
        .navigationTitle(friend.name)
        .navigationBarTitleDisplayMode(.inline)
        .task(id: friend.id) { await model.loadFriendBooks(friend) }
        .refreshable { await model.loadFriendBooks(friend) }
    }
}

struct ShareLibraryView: View {
    var model: LibraryModel
    @State private var link: String? = nil

    private var name: String { model.settings.shareName.trimmingCharacters(in: .whitespaces) }
    private var allShared: Bool {
        !model.books.isEmpty && model.books.allSatisfy { model.settings.sharedBooks.contains($0.id) }
    }
    private var status: String {
        guard model.settings.sharing else { return "Off. Nobody can see your books." }
        return switch model.peerStatus {
        case .ready: "On. Friends can get books while Booknotes is open."
        case .noConnection: "No internet connection."
        case .failed: "Sharing could not be started on this phone."
        case .off, .starting: "Connecting…"
        }
    }

    var body: some View {
        @Bindable var settings = model.settings
        List {
            Section {
                TextField("Your name", text: $settings.shareName)
                    .onChange(of: settings.shareName) { _, value in
                        if value.count > ReaderSettings.maxNameLength {
                            settings.shareName = String(value.prefix(ReaderSettings.maxNameLength))
                        }
                    }
                Toggle("Share my library", isOn: .init(get: { settings.sharing }, set: { model.changeSharing($0) }))
                    .disabled(!settings.sharing && name.isEmpty)
            } footer: { Text("Friends find your library with this name.\n\(status)") }

            if settings.sharing, !name.isEmpty, let link {
                Section {
                    if let code = QRCode.image(link) {
                        Image(uiImage: code).interpolation(.none).resizable().scaledToFit()
                            .frame(maxWidth: 240).frame(maxWidth: .infinity)
                            .accessibilityLabel("QR code with your invite")
                    }
                    Button("Send invite") { SharedText.invite(name: name, link: link) }
                } footer: { Text("Let your friend scan this code, or send the invite.") }
            }

            Section {
                Button(allShared ? "Share none" : "Share all") {
                    settings.sharedBooks = allShared ? [] : Set(model.books.map(\.id))
                }
                ForEach(model.books) { book in
                    Toggle(book.title, isOn: .init(
                        get: { settings.sharedBooks.contains(book.id) },
                        set: { if $0 { settings.sharedBooks.insert(book.id) } else { settings.sharedBooks.remove(book.id) } }
                    ))
                }
            } header: { Text("Books to share") } footer: {
                Text("Everyone with your invite can get these books. Share only books you may pass on, such as free Gutenberg books. Your notes are never shared here.")
            }
        }
        .navigationTitle("Share my library")
        .navigationBarTitleDisplayMode(.inline)
        .task(id: name) { link = await model.inviteLink() }
    }
}
