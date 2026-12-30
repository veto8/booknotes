import Observation
import UIKit
import WebKit

final class BookWebView: WKWebView {
    var onNote: (() -> Void)?
    var onShareQuote: (() -> Void)?

    override func buildMenu(with builder: UIMenuBuilder) {
        super.buildMenu(with: builder)
        guard builder.system == .context else { return }
        let note = UIAction(title: "Note") { [weak self] _ in self?.onNote?() }
        let share = UIAction(title: "Share quote") { [weak self] _ in self?.onShareQuote?() }
        builder.insertChild(UIMenu(title: "", options: .displayInline, children: [note, share]), atStartOfMenu: .root)
    }
}

private final class PageFiles: NSObject, WKURLSchemeHandler {
    static let scheme = "booknotes-page"
    static let policy = "default-src 'none'; script-src 'self' \(scheme):; "
        + "style-src 'self' \(scheme): blob: 'unsafe-inline'; img-src 'self' \(scheme): blob: data:; "
        + "font-src blob: data:; media-src blob: data:; connect-src 'self' \(scheme): blob: data:; "
        + "frame-src blob: data:; form-action 'none'; base-uri 'none'"
    private let book: URL
    private let bookPath: String

    init(book: URL, bookPath: String) {
        self.book = book
        self.bookPath = bookPath
    }

    func webView(_ webView: WKWebView, start task: WKURLSchemeTask) {
        let url = task.request.url!
        var data: Data?
        if url.path == bookPath {
            data = try? Data(contentsOf: book, options: .mappedIfSafe)
        } else if url.path.hasPrefix("/reader/"), !url.path.contains("..") {
            data = try? Data(contentsOf: Bundle.main.bundleURL.appendingPathComponent(String(url.path.dropFirst())))
        }
        let response = HTTPURLResponse(
            url: url, statusCode: data == nil ? 404 : 200, httpVersion: "HTTP/1.1",
            headerFields: [
                "Content-Type": type(url.path),
                "Content-Length": String(data?.count ?? 0),
                "Cache-Control": "no-store",
                "Content-Security-Policy": Self.policy,
            ]
        )!
        task.didReceive(response)
        task.didReceive(data ?? Data())
        task.didFinish()
    }

    func webView(_ webView: WKWebView, stop task: WKURLSchemeTask) {}

    private func type(_ path: String) -> String {
        switch (path as NSString).pathExtension {
        case "html": "text/html; charset=utf-8"
        case "js": "text/javascript; charset=utf-8"
        case "css": "text/css; charset=utf-8"
        default: "application/octet-stream"
        }
    }
}

private final class HostMessages: NSObject, WKScriptMessageHandler {
    weak var controller: ReaderController?

    func userContentController(_ content: WKUserContentController, didReceive message: WKScriptMessage) {
        guard let body = message.body as? [String: Any], let name = body["name"] as? String else { return }
        controller?.receive(name, (body["args"] as? [Any])?.first)
    }
}

@MainActor
@Observable
final class ReaderController: NSObject, WKNavigationDelegate {
    @ObservationIgnored let webView: BookWebView
    @ObservationIgnored let book: Book
    @ObservationIgnored private let model: LibraryModel
    @ObservationIgnored private var cfi: String

    private(set) var contents: [ContentsEntry] = []
    private(set) var chapter = ""
    private(set) var imageShown = false
    var menuRequested = false
    var draft: NoteDraft?
    var error: String?
    private var fraction: Double

    init(model: LibraryModel, book: Book, startCfi: String?) {
        self.model = model
        self.book = book
        cfi = startCfi ?? book.position?.cfi ?? ""
        fraction = book.position?.fraction ?? 0

        let messages = HostMessages()
        let configuration = WKWebViewConfiguration()
        configuration.setURLSchemeHandler(
            PageFiles(book: model.files.book(book.id, book.format), bookPath: "/book.\(book.format)"),
            forURLScheme: PageFiles.scheme
        )
        configuration.userContentController.add(messages, name: "host")
        configuration.userContentController.addUserScript(WKUserScript(
            source: """
                window.host = new Proxy({}, {
                    get: (_, name) => (...args) =>
                        window.webkit.messageHandlers.host.postMessage({ name: String(name), args }),
                })
                """,
            injectionTime: .atDocumentStart, forMainFrameOnly: true
        ))
        webView = BookWebView(frame: .zero, configuration: configuration)
        super.init()

        messages.controller = self
        webView.navigationDelegate = self
        webView.isOpaque = false
        webView.scrollView.isScrollEnabled = false
        webView.scrollView.contentInsetAdjustmentBehavior = .never
        webView.onNote = { [weak self] in self?.readSelection { self?.makeDraft($0, $1) } }
        webView.onShareQuote = { [weak self] in
            self?.readSelection { _, text in SharedText.quote(book, text) }
        }
        webView.load(URLRequest(url: URL(string: "\(PageFiles.scheme)://app/reader/index.html")!))
    }

    var notes: [Note] { model.notes(of: book.id) }

    func applyStyle() { run("reader.setStyle(\(json(style)))") }

    func goTo(_ target: String) { run("reader.goTo(\(json(target)))") }

    func closeImage() { run("reader.closeImage()") }

    func saveNote(_ draft: NoteDraft, text: String) {
        guard model.saveNote(book.id, draft, text: text) else { return }
        self.draft = nil
        run("reader.addNote(\(json(draft.cfi)))")
    }

    func deleteNote(_ note: Note) {
        model.deleteNotes([note])
        draft = nil
        if !notes.contains(where: { $0.cfi == note.cfi }) { run("reader.removeNote(\(json(note.cfi)))") }
    }

    func edit(_ note: Note) {
        draft = NoteDraft(cfi: note.cfi, quote: note.quote, chapter: note.chapter, fraction: note.fraction, existing: note)
    }

    func close() {
        webView.stopLoading()
        webView.configuration.userContentController.removeScriptMessageHandler(forName: "host")
    }

    fileprivate func receive(_ name: String, _ value: Any?) {
        let text = value as? String ?? ""
        let object = try? JSONSerialization.jsonObject(with: Data(text.utf8))
        let values = object as? [String: Any] ?? [:]
        switch name {
        case "ready":
            let options: [String: Any] = [
                "file": "/book.\(book.format)", "cfi": cfi,
                "notes": Array(Set(notes.map(\.cfi))), "style": style,
            ]
            run("reader.open(\(json(options)))")
        case "opened":
            contents = (object as? [[String: Any]] ?? []).map {
                ContentsEntry(
                    label: $0["label"] as? String ?? "", href: $0["href"] as? String ?? "", level: $0["level"] as? Int ?? 0
                )
            }
        case "details":
            model.updateDetails(
                book.id, title: values["title"] as? String ?? "", author: values["author"] as? String ?? "",
                cover: (values["cover"] as? String).flatMap { Data(base64Encoded: $0) }.flatMap { $0.isEmpty ? nil : $0 }
            )
        case "relocated":
            cfi = values["cfi"] as? String ?? cfi
            fraction = (values["fraction"] as? NSNumber)?.doubleValue ?? fraction
            chapter = values["chapter"] as? String ?? ""
            model.savePosition(book.id, cfi: cfi, fraction: fraction)
        case "showMenu":
            menuRequested = true
        case "imageShown":
            imageShown = value as? Bool ?? false
        case "noteTapped":
            if let note = notes.first(where: { $0.cfi == text }) { edit(note) }
        case "openLink":
            if let url = URL(string: text), ["http", "https", "mailto"].contains(url.scheme?.lowercased() ?? "") {
                UIApplication.shared.open(url)
            }
        case "failed":
            error = text
        default:
            break
        }
    }

    func webView(
        _ webView: WKWebView, decidePolicyFor action: WKNavigationAction,
        decisionHandler: @escaping (WKNavigationActionPolicy) -> Void
    ) {
        let own = action.request.url?.scheme == PageFiles.scheme
        decisionHandler(action.targetFrame?.isMainFrame == false || own ? .allow : .cancel)
    }

    func webViewWebContentProcessDidTerminate(_ webView: WKWebView) {
        error = "The page view stopped. Please open the book again."
    }

    private var style: [String: Any] {
        ["fontSize": model.settings.fontSize, "theme": model.settings.theme.rawValue]
    }

    private func readSelection(_ use: @escaping (String, String) -> Void) {
        webView.evaluateJavaScript("JSON.stringify(reader.selection())") { result, _ in
            guard let text = result as? String,
                  let values = try? JSONSerialization.jsonObject(with: Data(text.utf8)) as? [String: String]
            else { return }
            use(values["cfi"] ?? "", values["text"] ?? "")
        }
    }

    private func makeDraft(_ cfi: String, _ quote: String) {
        draft = NoteDraft(
            cfi: cfi, quote: quote, chapter: chapter, fraction: fraction,
            existing: notes.first { $0.cfi == cfi }
        )
    }

    private func run(_ script: String) { webView.evaluateJavaScript("\(script); null") }

    private func json(_ value: Any) -> String {
        let data = try? JSONSerialization.data(withJSONObject: value, options: .fragmentsAllowed)
        return data.map { String(decoding: $0, as: UTF8.self) } ?? "null"
    }
}
