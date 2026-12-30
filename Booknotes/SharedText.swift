import UIKit

@MainActor
enum SharedText {
    static func quote(_ book: Book, _ quote: String) { send("“\(quote)”\n\n\(source(book))") }

    static func note(_ book: Book, _ note: Note) { send("\(format(note))\n\n\(source(book))") }

    static func notes(_ notes: [SavedNote]) {
        var order: [String] = []
        for saved in notes where !order.contains(saved.book.id) { order.append(saved.book.id) }
        send(order.map { id in
            let group = notes.filter { $0.book.id == id }
            return source(group[0].book) + "\n\n" + group.map { format($0.note) }.joined(separator: "\n\n---\n\n")
        }.joined(separator: "\n\n==========\n\n"))
    }

    static func invite(name: String, link: String) {
        send("\(name) shares books with you in Booknotes. Open Friends, tap Paste invite and paste this message:\n\n\(link)")
    }

    private static func format(_ note: Note) -> String {
        [note.chapter, "“\(note.quote)”", note.text].filter { !$0.isEmpty }.joined(separator: "\n")
    }

    private static func source(_ book: Book) -> String {
        book.author.isEmpty ? book.title : "\(book.author): \(book.title)"
    }

    private static func send(_ text: String) {
        let windows = UIApplication.shared.connectedScenes.compactMap { ($0 as? UIWindowScene)?.keyWindow }
        guard var top = windows.first?.rootViewController else { return }
        while let next = top.presentedViewController, !next.isBeingDismissed { top = next }
        let sheet = UIActivityViewController(activityItems: [text], applicationActivities: nil)
        sheet.popoverPresentationController?.sourceView = top.view
        sheet.popoverPresentationController?.sourceRect = CGRect(x: top.view.bounds.midX, y: top.view.bounds.midY, width: 0, height: 0)
        sheet.popoverPresentationController?.permittedArrowDirections = []
        top.present(sheet, animated: true)
    }
}
