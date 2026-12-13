import Foundation

struct ChapterRequest: Equatable {
    var id: Int
    var index: Int
    var fragment: String?
    var progress: Double
}

final class ReaderModel: ObservableObject {
    let book: Book
    let rootDir: URL

    @Published var request: ChapterRequest
    @Published var chapter: Int
    @Published var progress: Double
    @Published var showChrome = true

    var onSave: ((Int, Double) -> Void)?
    private var counter = 0
    private var saveWork: DispatchWorkItem?

    init(book: Book, rootDir: URL) {
        self.book = book
        self.rootDir = rootDir
        let ch = min(max(book.lastChapter, 0), max(book.spine.count - 1, 0))
        chapter = ch
        progress = book.lastProgress
        request = ChapterRequest(id: 0, index: ch, fragment: nil, progress: book.lastProgress)
    }

    func go(to index: Int, fragment: String? = nil, progress p: Double = 0) {
        guard book.spine.indices.contains(index) else { return }
        counter += 1
        chapter = index
        progress = p
        request = ChapterRequest(id: counter, index: index, fragment: fragment, progress: p)
        flushSoon()
    }

    func next() { go(to: chapter + 1) }
    func prev() { go(to: chapter - 1) }

    func openLink(path: String, fragment: String?) {
        if let i = book.spine.firstIndex(where: { $0.href == path }) {
            go(to: i, fragment: fragment)
        }
    }

    func report(progress p: Double) {
        progress = p
        flushSoon()
    }

    func flush() {
        saveWork?.cancel()
        onSave?(chapter, progress)
    }

    private func flushSoon() {
        saveWork?.cancel()
        let w = DispatchWorkItem { [weak self] in self?.flush() }
        saveWork = w
        DispatchQueue.main.asyncAfter(deadline: .now() + 2, execute: w)
    }

    var chapterTitle: String {
        if let t = book.toc.last(where: { $0.spineIndex <= chapter }) { return t.title }
        return "Section \(chapter + 1)"
    }

    var overallPercent: Int {
        guard !book.spine.isEmpty else { return 0 }
        let v = (Double(chapter) + progress) / Double(book.spine.count)
        return Int(min(1, max(0, v)) * 100)
    }
}
