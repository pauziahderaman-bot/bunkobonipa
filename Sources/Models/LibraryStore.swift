import Foundation

final class LibraryStore: ObservableObject {
    @Published private(set) var books: [Book] = []
    @Published var openBook: Book?
    @Published var message: String?

    let booksRoot: URL
    private let indexURL: URL

    init() {
        let fm = FileManager.default
        let support = fm.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
        try? fm.createDirectory(at: support, withIntermediateDirectories: true)
        booksRoot = support.appendingPathComponent("Books", isDirectory: true)
        indexURL = support.appendingPathComponent("library.json")
        try? fm.createDirectory(at: booksRoot, withIntermediateDirectories: true)
        if let data = try? Data(contentsOf: indexURL),
           let decoded = try? JSONDecoder().decode([Book].self, from: data) {
            books = decoded
        }
    }

    var sortedBooks: [Book] {
        books.sorted { ($0.lastReadAt ?? $0.addedAt) > ($1.lastReadAt ?? $1.addedAt) }
    }

    func dir(for book: Book) -> URL {
        booksRoot.appendingPathComponent(book.id, isDirectory: true)
    }

    func book(forSource id: String) -> Book? {
        books.first { $0.sourceID == id }
    }

    func open(_ book: Book) {
        openBook = books.first { $0.id == book.id } ?? book
    }

    @MainActor
    func importEPUB(from fileURL: URL, sourceID: String?) async throws -> Book {
        let root = booksRoot
        let book = try await Task.detached(priority: .userInitiated) {
            try EPUBImporter.importBook(from: fileURL, into: root, sourceID: sourceID)
        }.value
        books.insert(book, at: 0)
        save()
        return book
    }

    @MainActor
    func importExternal(_ url: URL) async {
        let scoped = url.startAccessingSecurityScopedResource()
        defer { if scoped { url.stopAccessingSecurityScopedResource() } }
        do {
            let b = try await importEPUB(from: url, sourceID: nil)
            message = "Imported “\(b.title)”."
        } catch {
            message = error.localizedDescription
        }
    }

    func delete(_ book: Book) {
        try? FileManager.default.removeItem(at: dir(for: book))
        books.removeAll { $0.id == book.id }
        save()
    }

    func deleteAll() {
        for b in books { try? FileManager.default.removeItem(at: dir(for: b)) }
        books.removeAll()
        save()
    }

    func saveProgress(bookID: String, chapter: Int, progress: Double) {
        guard let i = books.firstIndex(where: { $0.id == bookID }) else { return }
        books[i].lastChapter = chapter
        books[i].lastProgress = progress
        books[i].lastReadAt = Date()
        save()
    }

    private func save() {
        if let data = try? JSONEncoder().encode(books) {
            try? data.write(to: indexURL, options: .atomic)
        }
    }
}
