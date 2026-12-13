import Foundation

enum EPUBError: LocalizedError {
    case notAnEPUB
    case missingPackage
    case emptyBook
    case unsupported(String)

    var errorDescription: String? {
        switch self {
        case .notAnEPUB: return "This file is not a valid EPUB."
        case .missingPackage: return "The EPUB is missing its package (OPF) file."
        case .emptyBook: return "The EPUB has no readable chapters."
        case .unsupported(let s): return s
        }
    }
}

func localName(_ s: String) -> String {
    if let r = s.lastIndex(of: ":") { return String(s[s.index(after: r)...]) }
    return s
}

func collapse(_ s: String) -> String {
    s.split(whereSeparator: { $0.isWhitespace }).joined(separator: " ")
}

enum EPUBImporter {
    static func importBook(from epubURL: URL, into root: URL, sourceID: String?) throws -> Book {
        let id = UUID().uuidString
        let dest = root.appendingPathComponent(id, isDirectory: true)
        let fm = FileManager.default
        try fm.createDirectory(at: dest, withIntermediateDirectories: true)
        do {
            let zip = try ZipArchive(url: epubURL)
            try zip.extractAll(to: dest)
            return try parse(bookDir: dest, id: id, sourceID: sourceID,
                             fallbackTitle: epubURL.deletingPathExtension().lastPathComponent)
        } catch {
            try? fm.removeItem(at: dest)
            throw error
        }
    }

    static func resolve(_ href: String, relativeTo dir: String) -> String {
        let decoded = href.removingPercentEncoding ?? href
        let base = URL(fileURLWithPath: "/" + dir, isDirectory: true)
        let full = base.appendingPathComponent(decoded).standardized.path
        return String(full.dropFirst())
    }

    static func parse(bookDir: URL, id: String, sourceID: String?, fallbackTitle: String) throws -> Book {
        guard let cdata = try? Data(contentsOf: bookDir.appendingPathComponent("META-INF/container.xml")) else {
            throw EPUBError.missingPackage
        }
        let cp = ContainerParser()
        cp.parse(cdata)
        guard let opfPathRaw = cp.rootfile else { throw EPUBError.missingPackage }
        let opfPath = opfPathRaw.removingPercentEncoding ?? opfPathRaw
        guard let odata = try? Data(contentsOf: bookDir.appendingPathComponent(opfPath)) else {
            throw EPUBError.missingPackage
        }
        let opf = OPFParser()
        opf.parse(odata)
        let opfDir = (opfPath as NSString).deletingLastPathComponent

        var spine: [SpineItem] = []
        var pathToIndex: [String: Int] = [:]
        for idref in opf.spine {
            guard let item = opf.manifest[idref] else { continue }
            if item.mediaType == "application/x-dtbncx+xml" { continue }
            let path = resolve(item.href, relativeTo: opfDir)
            if pathToIndex[path] == nil { pathToIndex[path] = spine.count }
            spine.append(SpineItem(href: path))
        }
        guard !spine.isEmpty else { throw EPUBError.emptyBook }

        // Cover
        var coverFile: String?
        if let c = opf.manifest.values.first(where: { $0.properties.contains("cover-image") }) {
            coverFile = resolve(c.href, relativeTo: opfDir)
        } else if let cid = opf.coverID, let c = opf.manifest[cid] {
            coverFile = resolve(c.href, relativeTo: opfDir)
        }
        if let cf = coverFile,
           !FileManager.default.fileExists(atPath: bookDir.appendingPathComponent(cf).path) {
            coverFile = nil
        }

        // Table of contents
        var toc: [TOCItem] = []
        if let nav = opf.manifest.values.first(where: { $0.properties.contains("nav") }) {
            let navPath = resolve(nav.href, relativeTo: opfDir)
            if let d = try? Data(contentsOf: bookDir.appendingPathComponent(navPath)) {
                let p = NavParser()
                p.parse(d)
                toc = mapTOC(p.items, baseDir: (navPath as NSString).deletingLastPathComponent, map: pathToIndex)
            }
        }
        if toc.isEmpty {
            var ncx: ManifestItem?
            if let tid = opf.spineTOC { ncx = opf.manifest[tid] }
            if ncx == nil { ncx = opf.manifest.values.first(where: { $0.mediaType == "application/x-dtbncx+xml" }) }
            if let ncx = ncx {
                let ncxPath = resolve(ncx.href, relativeTo: opfDir)
                if let d = try? Data(contentsOf: bookDir.appendingPathComponent(ncxPath)) {
                    let p = NCXParser()
                    p.parse(d)
                    toc = mapTOC(p.items, baseDir: (ncxPath as NSString).deletingLastPathComponent, map: pathToIndex)
                }
            }
        }

        let title = opf.title.isEmpty ? fallbackTitle : opf.title
        return Book(id: id, title: title, author: opf.creators.joined(separator: ", "),
                    coverFile: coverFile, spine: spine, toc: toc,
                    rtl: opf.pageDirection == "rtl", addedAt: Date(), sourceID: sourceID)
    }

    private static func mapTOC(_ raw: [NavParser.Raw], baseDir: String, map: [String: Int]) -> [TOCItem] {
        var out: [TOCItem] = []
        for r in raw {
            let parts = r.href.split(separator: "#", maxSplits: 1, omittingEmptySubsequences: false)
            guard let first = parts.first else { continue }
            let frag = parts.count > 1 ? String(parts[1]) : nil
            let path = resolve(String(first), relativeTo: baseDir)
            guard let idx = map[path], !r.title.isEmpty else { continue }
            out.append(TOCItem(title: r.title, spineIndex: idx,
                               fragment: (frag?.isEmpty ?? true) ? nil : frag, level: r.level))
        }
        return out
    }
}

// MARK: - XML parsers

final class ContainerParser: NSObject, XMLParserDelegate {
    var rootfile: String?

    func parse(_ data: Data) {
        let p = XMLParser(data: data)
        p.delegate = self
        p.parse()
    }

    func parser(_ parser: XMLParser, didStartElement elementName: String, namespaceURI: String?,
                qualifiedName qName: String?, attributes attributeDict: [String: String] = [:]) {
        if localName(elementName) == "rootfile", rootfile == nil {
            rootfile = attributeDict["full-path"]
        }
    }
}

struct ManifestItem {
    var id: String
    var href: String
    var mediaType: String
    var properties: [String]
}

final class OPFParser: NSObject, XMLParserDelegate {
    var title = ""
    var creators: [String] = []
    var manifest: [String: ManifestItem] = [:]
    var spine: [String] = []
    var spineTOC: String?
    var pageDirection: String?
    var coverID: String?

    private var capture: String?
    private var buf = ""

    func parse(_ data: Data) {
        let p = XMLParser(data: data)
        p.delegate = self
        p.parse()
    }

    func parser(_ parser: XMLParser, didStartElement elementName: String, namespaceURI: String?,
                qualifiedName qName: String?, attributes a: [String: String] = [:]) {
        switch localName(elementName) {
        case "title":
            if title.isEmpty { capture = "title"; buf = "" }
        case "creator":
            capture = "creator"; buf = ""
        case "item":
            if let id = a["id"], let href = a["href"] {
                let props = (a["properties"] ?? "").split(separator: " ").map(String.init)
                manifest[id] = ManifestItem(id: id, href: href, mediaType: a["media-type"] ?? "", properties: props)
            }
        case "itemref":
            if let r = a["idref"] { spine.append(r) }
        case "spine":
            spineTOC = a["toc"]
            pageDirection = a["page-progression-direction"]
        case "meta":
            if a["name"] == "cover" { coverID = a["content"] }
        default:
            break
        }
    }

    func parser(_ parser: XMLParser, foundCharacters string: String) {
        if capture != nil { buf += string }
    }

    func parser(_ parser: XMLParser, didEndElement elementName: String, namespaceURI: String?,
                qualifiedName qName: String?) {
        let n = localName(elementName)
        if n == "title", capture == "title" {
            title = collapse(buf); capture = nil
        } else if n == "creator", capture == "creator" {
            let c = collapse(buf)
            if !c.isEmpty { creators.append(c) }
            capture = nil
        }
    }
}

final class NavParser: NSObject, XMLParserDelegate {
    struct Raw {
        var title: String
        var href: String
        var level: Int
    }

    var items: [Raw] = []
    private var inToc = false
    private var depth = 0
    private var inA = false
    private var href = ""
    private var buf = ""

    func parse(_ data: Data) {
        let p = XMLParser(data: data)
        p.delegate = self
        p.shouldResolveExternalEntities = false
        p.parse()
    }

    func parser(_ parser: XMLParser, didStartElement elementName: String, namespaceURI: String?,
                qualifiedName qName: String?, attributes a: [String: String] = [:]) {
        let n = localName(elementName)
        if n == "nav" {
            let t = a["epub:type"] ?? a["type"] ?? ""
            if t.contains("toc") { inToc = true; depth = 0 }
        } else if inToc && n == "ol" {
            depth += 1
        } else if inToc && n == "a" {
            inA = true
            href = a["href"] ?? ""
            buf = ""
        }
    }

    func parser(_ parser: XMLParser, foundCharacters string: String) {
        if inA { buf += string }
    }

    func parser(_ parser: XMLParser, didEndElement elementName: String, namespaceURI: String?,
                qualifiedName qName: String?) {
        let n = localName(elementName)
        if n == "a", inA {
            items.append(Raw(title: collapse(buf), href: href, level: max(0, depth - 1)))
            inA = false
        } else if n == "ol", inToc {
            depth -= 1
        } else if n == "nav", inToc {
            inToc = false
        }
    }
}

final class NCXParser: NSObject, XMLParserDelegate {
    var items: [NavParser.Raw] = []
    private var stack: [Int] = []
    private var inLabel = false
    private var inText = false
    private var buf = ""

    func parse(_ data: Data) {
        let p = XMLParser(data: data)
        p.delegate = self
        p.parse()
    }

    func parser(_ parser: XMLParser, didStartElement elementName: String, namespaceURI: String?,
                qualifiedName qName: String?, attributes a: [String: String] = [:]) {
        switch localName(elementName) {
        case "navPoint":
            items.append(NavParser.Raw(title: "", href: "", level: stack.count))
            stack.append(items.count - 1)
        case "navLabel":
            inLabel = true
        case "text":
            if inLabel { inText = true; buf = "" }
        case "content":
            if let last = stack.last, items[last].href.isEmpty {
                items[last].href = a["src"] ?? ""
            }
        default:
            break
        }
    }

    func parser(_ parser: XMLParser, foundCharacters string: String) {
        if inText { buf += string }
    }

    func parser(_ parser: XMLParser, didEndElement elementName: String, namespaceURI: String?,
                qualifiedName qName: String?) {
        switch localName(elementName) {
        case "text":
            if inText, let last = stack.last, items[last].title.isEmpty {
                items[last].title = collapse(buf)
            }
            inText = false
        case "navLabel":
            inLabel = false
        case "navPoint":
            if !stack.isEmpty { stack.removeLast() }
        default:
            break
        }
    }
}
