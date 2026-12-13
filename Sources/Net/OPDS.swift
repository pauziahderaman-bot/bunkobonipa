import Foundation

struct OPDSLink: Hashable {
    var url: URL
    var rel: String
    var type: String
    var title: String

    var isEPUB: Bool {
        type.lowercased().contains("epub") || url.pathExtension.lowercased() == "epub"
    }
}

struct OPDSEntry: Identifiable, Hashable {
    var id: String = ""
    var title: String = ""
    var authors: [String] = []
    var summary: String = ""
    var updated: String = ""
    var category: String = ""
    var links: [OPDSLink] = []

    var acquisitions: [OPDSLink] {
        links.filter { $0.rel.hasPrefix("http://opds-spec.org/acquisition") || $0.isEPUB }
    }
    var epub: OPDSLink? { acquisitions.first { $0.isEPUB } }
    var isBook: Bool { !acquisitions.isEmpty }

    /// "View series" feed offered by book entries (rel="related").
    var seriesURL: URL? {
        links.first { $0.rel == "related" && $0.type.contains("atom+xml") }?.url
    }

    /// Stable identity for a book across feeds (entry ids differ per feed).
    var sourceKey: String {
        if let u = epub?.url,
           let comps = URLComponents(url: u, resolvingAgainstBaseURL: false),
           let bid = comps.queryItems?.first(where: { $0.name == "id" })?.value {
            let lang = comps.queryItems?.first(where: { $0.name == "lang" })?.value ?? ""
            return "\(comps.host ?? ""):\(lang):\(bid)"
        }
        return id
    }

    var navURL: URL? {
        guard !isBook else { return nil }
        if let l = links.first(where: { $0.type.contains("atom+xml") && $0.rel != "self" }) { return l.url }
        return links.first(where: { $0.rel == "subsection" })?.url
    }

    private var coverLink: OPDSLink? {
        links.first { $0.rel == "http://opds-spec.org/image" || $0.rel == "x-stanza-cover-image" }
            ?? links.first { $0.rel.contains("image") && !$0.rel.contains("thumbnail") }
    }
    private var thumbLink: OPDSLink? {
        links.first { $0.rel == "http://opds-spec.org/image/thumbnail" || $0.rel == "x-stanza-cover-image-thumbnail" }
    }

    var coverURL: URL? { (coverLink ?? thumbLink)?.url }
    var thumbURL: URL? { (thumbLink ?? coverLink)?.url }
}

struct OPDSFeed {
    var title = ""
    var entries: [OPDSEntry] = []
    var next: URL?
    var searchTemplate: String?
    var searchDescriptionURL: URL?
    var selfURL: URL?
}

enum OPDSError: LocalizedError {
    case http(Int)
    case invalidFeed
    case noSearch

    var errorDescription: String? {
        switch self {
        case .http(let c): return "The server returned HTTP \(c)."
        case .invalidFeed: return "The server did not return a valid OPDS feed."
        case .noSearch: return "This catalog does not support search."
        }
    }
}

enum OPDSClient {
    static let userAgent = "BunkobonReader/1.0 (iOS; OPDS client)"

    static func request(_ url: URL) -> URLRequest {
        var r = URLRequest(url: url)
        r.setValue(userAgent, forHTTPHeaderField: "User-Agent")
        r.setValue("application/atom+xml, application/xml;q=0.9, */*;q=0.8", forHTTPHeaderField: "Accept")
        r.timeoutInterval = 30
        return r
    }

    static func downloadRequest(_ url: URL) -> URLRequest {
        var r = URLRequest(url: url)
        r.setValue(userAgent, forHTTPHeaderField: "User-Agent")
        r.setValue("application/epub+zip, application/octet-stream, */*;q=0.8", forHTTPHeaderField: "Accept")
        r.timeoutInterval = 120
        return r
    }

    static func fetchData(_ url: URL) async throws -> (Data, URL) {
        let (data, resp) = try await URLSession.shared.data(for: request(url))
        if let http = resp as? HTTPURLResponse, !(200..<300).contains(http.statusCode) {
            throw OPDSError.http(http.statusCode)
        }
        return (data, resp.url ?? url)
    }

    static func fetchFeed(_ url: URL) async throws -> OPDSFeed {
        let (data, finalURL) = try await fetchData(url)
        let parser = OPDSParser(baseURL: finalURL)
        guard parser.parse(data) else { throw OPDSError.invalidFeed }
        return parser.feed
    }

    static func searchURL(template: String, query: String) -> URL? {
        let allowed = CharacterSet(charactersIn: "abcdefghijklmnopqrstuvwxyzABCDEFGHIJKLMNOPQRSTUVWXYZ0123456789-._~")
        let enc = query.addingPercentEncoding(withAllowedCharacters: allowed) ?? query
        var s = template.replacingOccurrences(of: "{searchTerms}", with: enc)
        s = s.replacingOccurrences(of: "\\{[^}]*\\}", with: "", options: .regularExpression)
        return URL(string: s)
    }
}

/// Parses OPDS 1.x (Atom) feeds and single-entry documents.
final class OPDSParser: NSObject, XMLParserDelegate {
    private(set) var feed = OPDSFeed()
    private let baseURL: URL
    private var current: OPDSEntry?
    private var inAuthor = false
    private var capturing: String?
    private var buf = ""

    init(baseURL: URL) {
        self.baseURL = baseURL
        super.init()
        feed.selfURL = baseURL
    }

    func parse(_ data: Data) -> Bool {
        let p = XMLParser(data: data)
        p.delegate = self
        p.shouldResolveExternalEntities = false
        let ok = p.parse()
        if feed.title.isEmpty { feed.title = feed.entries.first?.title ?? "" }
        return ok || !feed.entries.isEmpty
    }

    static func absolutize(_ href: String, base: URL) -> String {
        if href.lowercased().hasPrefix("http") { return href }
        if href.hasPrefix("/") {
            guard var comps = URLComponents(url: base, resolvingAgainstBaseURL: false) else { return href }
            comps.path = ""
            comps.query = nil
            comps.fragment = nil
            return (comps.string ?? "") + href
        }
        return base.deletingLastPathComponent().absoluteString + href
    }

    private func name(_ s: String) -> String {
        s.hasPrefix("atom:") ? String(s.dropFirst(5)) : s
    }

    func parser(_ parser: XMLParser, didStartElement elementName: String, namespaceURI: String?,
                qualifiedName qName: String?, attributes a: [String: String] = [:]) {
        let n = name(elementName)

        if let c = capturing, c == "summary" || c == "content",
           ["p", "div", "br", "li"].contains(n) {
            buf += "\n"
        }

        switch n {
        case "entry":
            current = OPDSEntry()
        case "author":
            inAuthor = true
        case "category":
            if current != nil { current?.category = a["label"] ?? a["term"] ?? "" }
        case "link":
            handleLink(a)
        case "title", "id", "summary", "content", "name", "updated":
            if capturing == nil { capturing = n; buf = "" }
        default:
            break
        }
    }

    private func handleLink(_ a: [String: String]) {
        let rel = a["rel"] ?? ""
        let type = a["type"] ?? ""
        guard let href = a["href"] else { return }

        if current == nil && rel == "search" {
            if href.contains("{searchTerms}") {
                feed.searchTemplate = OPDSParser.absolutize(href, base: baseURL)
            } else if type.contains("opensearch"), let u = URL(string: href, relativeTo: baseURL)?.absoluteURL {
                feed.searchDescriptionURL = u
            }
            return
        }

        guard let url = URL(string: href, relativeTo: baseURL)?.absoluteURL else { return }
        let link = OPDSLink(url: url, rel: rel, type: type, title: a["title"] ?? "")
        if current != nil {
            current?.links.append(link)
        } else if rel == "next" {
            feed.next = url
        }
    }

    func parser(_ parser: XMLParser, foundCharacters string: String) {
        if capturing != nil { buf += string }
    }

    func parser(_ parser: XMLParser, foundCDATA CDATABlock: Data) {
        if capturing != nil, let s = String(data: CDATABlock, encoding: .utf8) { buf += s }
    }

    func parser(_ parser: XMLParser, didEndElement elementName: String, namespaceURI: String?,
                qualifiedName qName: String?) {
        let n = name(elementName)
        if let c = capturing, c == n {
            let text = buf.trimmingCharacters(in: .whitespacesAndNewlines)
            capturing = nil
            assign(n, text)
        } else if n == "author" {
            inAuthor = false
        } else if n == "entry" {
            if var e = current {
                if e.id.isEmpty { e.id = e.acquisitions.first?.url.absoluteString ?? UUID().uuidString }
                feed.entries.append(e)
            }
            current = nil
        }
    }

    private func assign(_ n: String, _ text: String) {
        switch n {
        case "title":
            if current != nil { current?.title = text }
            else if feed.title.isEmpty { feed.title = text }
        case "id":
            if current != nil { current?.id = text }
        case "name":
            if inAuthor, current != nil, !text.isEmpty { current?.authors.append(text) }
        case "summary":
            if current != nil { current?.summary = Self.cleanHTML(text) }
        case "content":
            if current != nil, current?.summary.isEmpty == true { current?.summary = Self.cleanHTML(text) }
        case "updated":
            if current != nil { current?.updated = text }
        default:
            break
        }
    }

    static func cleanHTML(_ s: String) -> String {
        var t = s.replacingOccurrences(of: "<br\\s*/?>", with: "\n", options: .regularExpression)
        t = t.replacingOccurrences(of: "</p>", with: "\n\n")
        t = t.replacingOccurrences(of: "<[^>]+>", with: "", options: .regularExpression)
        let table: [(String, String)] = [("&lt;", "<"), ("&gt;", ">"), ("&quot;", "\""),
                                         ("&#39;", "'"), ("&nbsp;", " "), ("&amp;", "&")]
        for (k, v) in table { t = t.replacingOccurrences(of: k, with: v) }
        t = t.replacingOccurrences(of: "\n{3,}", with: "\n\n", options: .regularExpression)
        return t.trimmingCharacters(in: .whitespacesAndNewlines)
    }
}

final class OpenSearchParser: NSObject, XMLParserDelegate {
    var template: String?
    private var foundAtom = false

    func parse(_ data: Data) {
        let p = XMLParser(data: data)
        p.delegate = self
        p.parse()
    }

    func parser(_ parser: XMLParser, didStartElement elementName: String, namespaceURI: String?,
                qualifiedName qName: String?, attributes a: [String: String] = [:]) {
        guard localName(elementName) == "Url", let t = a["template"], t.contains("{searchTerms}") else { return }
        let isAtom = (a["type"] ?? "").contains("atom")
        if template == nil || (isAtom && !foundAtom) {
            template = t
            foundAtom = isAtom
        }
    }
}

/// Downloads a file with progress reporting.
final class Downloader: NSObject, URLSessionDownloadDelegate {
    private var continuation: CheckedContinuation<URL, Error>?
    private let onProgress: (Double) -> Void
    private var session: URLSession?

    init(onProgress: @escaping (Double) -> Void) {
        self.onProgress = onProgress
    }

    func download(_ url: URL) async throws -> URL {
        try await withCheckedThrowingContinuation { cont in
            self.continuation = cont
            let s = URLSession(configuration: .default, delegate: self, delegateQueue: nil)
            self.session = s
            s.downloadTask(with: OPDSClient.downloadRequest(url)).resume()
        }
    }

    func urlSession(_ session: URLSession, downloadTask: URLSessionDownloadTask, didWriteData bytesWritten: Int64,
                    totalBytesWritten: Int64, totalBytesExpectedToWrite: Int64) {
        guard totalBytesExpectedToWrite > 0 else { return }
        onProgress(Double(totalBytesWritten) / Double(totalBytesExpectedToWrite))
    }

    func urlSession(_ session: URLSession, downloadTask: URLSessionDownloadTask, didFinishDownloadingTo location: URL) {
        if let http = downloadTask.response as? HTTPURLResponse, !(200..<300).contains(http.statusCode) {
            continuation?.resume(throwing: OPDSError.http(http.statusCode))
            continuation = nil
            session.finishTasksAndInvalidate()
            return
        }
        let tmp = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString + ".epub")
        do {
            try FileManager.default.moveItem(at: location, to: tmp)
            continuation?.resume(returning: tmp)
        } catch {
            continuation?.resume(throwing: error)
        }
        continuation = nil
        session.finishTasksAndInvalidate()
    }

    func urlSession(_ session: URLSession, task: URLSessionTask, didCompleteWithError error: Error?) {
        if let error = error, let c = continuation {
            c.resume(throwing: error)
            continuation = nil
        }
        session.finishTasksAndInvalidate()
    }
}
