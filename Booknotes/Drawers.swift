import SwiftUI

struct DrawerHost<Main: View, Left: View, Right: View>: View {
    @Binding var leftOpen: Bool
    @Binding var rightOpen: Bool
    @ViewBuilder var main: Main
    @ViewBuilder var left: Left
    @ViewBuilder var right: Right

    var body: some View {
        ZStack {
            main
            if leftOpen || rightOpen {
                Color.black.opacity(leftOpen ? 0.4 : 0.001)
                    .ignoresSafeArea()
                    .onTapGesture(perform: close)
                    .accessibilityLabel("Close menu")
                    .accessibilityAddTraits(.isButton)
            }
            if leftOpen { drawer(left, edge: .leading, away: -1) }
            if rightOpen { drawer(right, edge: .trailing, away: 1) }
        }
        .animation(.easeOut(duration: 0.2), value: leftOpen)
        .animation(.easeOut(duration: 0.2), value: rightOpen)
    }

    private func drawer(_ content: some View, edge: Edge, away: CGFloat) -> some View {
        content
            .frame(width: 300)
            .frame(maxHeight: .infinity, alignment: .top)
            .background(Color(.systemBackground), ignoresSafeAreaEdges: .all)
            .shadow(radius: 8)
            .gesture(DragGesture().onEnded { if $0.translation.width * away > 60 { close() } })
            .frame(maxWidth: .infinity, alignment: edge == .leading ? .leading : .trailing)
            .transition(.move(edge: edge))
    }

    private func close() {
        leftOpen = false
        rightOpen = false
    }
}

struct DrawerItem: View {
    var label: String
    var selected = false
    var action: () -> Void

    var body: some View {
        Button(action: action) {
            Text(label)
                .fontWeight(selected ? .semibold : .regular)
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(.horizontal, 20)
                .padding(.vertical, 13)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .foregroundStyle(selected ? Color.accentColor : Color.primary)
    }
}

struct SettingsPanel<Extra: View>: View {
    var settings: ReaderSettings
    var onStyleChange: () -> Void = {}
    var onClose: () -> Void
    @ViewBuilder var extra: Extra
    @State private var page: InfoPage? = nil

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 0) {
                HStack {
                    Text("Settings").font(.title2.bold())
                    Spacer()
                    Button("Done", action: onClose)
                }
                .padding(20)
                Divider()

                SettingsSection(title: "Text size", detail: "Makes the text in books smaller or larger.") {
                    HStack {
                        sizeButton(size: 14, step: -10, label: "Smaller text")
                            .disabled(settings.fontSize <= ReaderSettings.fontSizes.lowerBound)
                        Text("\(settings.fontSize) %").font(.headline).frame(maxWidth: .infinity)
                        sizeButton(size: 24, step: 10, label: "Larger text")
                            .disabled(settings.fontSize >= ReaderSettings.fontSizes.upperBound)
                    }
                    Text("Example text")
                        .font(.system(size: 16 * CGFloat(settings.fontSize) / 100))
                        .foregroundStyle(settings.theme.text)
                        .padding(12)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .background(settings.theme.background, in: RoundedRectangle(cornerRadius: 8))
                        .overlay(RoundedRectangle(cornerRadius: 8).stroke(.separator))
                }

                SettingsSection(title: "Colors", detail: "Changes the book pages and the whole app.") {
                    HStack(spacing: 8) { ForEach(PageTheme.allCases) { themeCard($0) } }
                }

                extra
                Divider().padding(.top, 20)
                ForEach(InfoPage.allCases) { item in DrawerItem(label: item.label) { page = item } }
            }
        }
        .sheet(item: $page) { InfoView(page: $0) }
    }

    private func sizeButton(size: CGFloat, step: Int, label: String) -> some View {
        Button {
            settings.changeFontSize(step)
            onStyleChange()
        } label: {
            Text("A").font(.system(size: size)).frame(width: 52, height: 36)
        }
        .buttonStyle(.bordered)
        .accessibilityLabel(label)
    }

    private func themeCard(_ theme: PageTheme) -> some View {
        let selected = theme == settings.theme
        return Button {
            settings.theme = theme
            onStyleChange()
        } label: {
            VStack(spacing: 6) {
                Text("Aa").font(.title3).foregroundStyle(theme.text)
                    .frame(maxWidth: .infinity, minHeight: 60)
                    .background(theme.background, in: RoundedRectangle(cornerRadius: 12))
                    .overlay(RoundedRectangle(cornerRadius: 12)
                        .stroke(selected ? Color.accentColor : Color.gray, lineWidth: selected ? 3 : 1))
                Label(theme.label, systemImage: selected ? "largecircle.fill.circle" : "circle")
                    .font(.caption).labelStyle(.titleAndIcon)
            }
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(selected ? .isSelected : [])
    }
}

struct SettingsSection<Content: View>: View {
    var title: String
    var detail: String
    @ViewBuilder var content: Content

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            VStack(alignment: .leading, spacing: 2) {
                Text(title).font(.headline)
                Text(detail).font(.caption).foregroundStyle(.secondary)
            }
            content
        }
        .padding([.horizontal, .top], 20)
    }
}

enum InfoPage: String, CaseIterable, Identifiable {
    case help, about, contact

    var id: String { rawValue }
    var label: String { rawValue.capitalized }
}

private struct InfoView: View {
    var page: InfoPage
    @Environment(\.dismiss) private var dismiss

    private var lines: [String] {
        switch page {
        case .help: [
            "Turn pages: swipe, or tap the left or right side of the page.",
            "Chapters and notes: tap ☰ at the top left.",
            "Text size and colors: tap ⋮ at the top right.",
            "Write a note: hold a word, select the text, then tap Note.",
            "See all notes: tap ☰, then My notes. Tap Select to share or delete several.",
            "Share a passage: select the text, then tap Share quote.",
            "Share books: tap ☰, then Share my library. Add friends with their QR code, then search for their name in the library.",
            "Delete a book: swipe it to the left in the library.",
        ]
        case .about: [
            "Version \(Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "")",
            "Read books, mark passages, write notes and share them. No account, no AI, no ads.",
            "Free software under the GPL 3 license. The book pages are shown with foliate-js (MIT). Sharing uses iroh (MIT or Apache 2.0).",
        ]
        case .contact: ["Do you have a question, an idea or a problem? Write to us on the project page."]
        }
    }

    var body: some View {
        NavigationStack {
            List {
                ForEach(lines, id: \.self) { Text($0) }
                if page == .about { Link("Project page", destination: URL(string: "https://github.com/veto8/booknotes")!) }
                if page == .contact { Link("Write to us", destination: URL(string: "https://github.com/veto8/booknotes/issues")!) }
            }
            .navigationTitle(page == .about ? "About Booknotes" : page.label)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .confirmationAction) { Button("Close") { dismiss() } } }
        }
    }
}
