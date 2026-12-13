import SwiftUI
import UniformTypeIdentifiers

struct LibraryView: View {
    @EnvironmentObject var library: LibraryStore
    @State private var importing = false

    private let columns = [GridItem(.adaptive(minimum: 105), spacing: 14)]
    private var epubType: UTType { UTType(filenameExtension: "epub") ?? .data }

    var body: some View {
        NavigationView {
            Group {
                if library.books.isEmpty {
                    VStack(spacing: 10) {
                        Image(systemName: "books.vertical").font(.system(size: 44)).foregroundColor(.secondary)
                        Text("No books yet").font(.headline)
                        Text("Download volumes from the Browse tab, or tap + to import an EPUB file.")
                            .font(.subheadline).foregroundColor(.secondary)
                            .multilineTextAlignment(.center).padding(.horizontal, 40)
                    }
                } else {
                    ScrollView {
                        LazyVGrid(columns: columns, spacing: 18) {
                            ForEach(library.sortedBooks) { book in cell(book) }
                        }
                        .padding()
                    }
                }
            }
            .navigationTitle("Library")
            .toolbar {
                ToolbarItem(placement: .navigationBarTrailing) {
                    Button { importing = true } label: { Image(systemName: "plus") }
                }
            }
            .fileImporter(isPresented: $importing, allowedContentTypes: [epubType],
                          allowsMultipleSelection: true) { result in
                if case .success(let urls) = result {
                    Task { for u in urls { await library.importExternal(u) } }
                }
            }
        }
        .navigationViewStyle(.stack)
    }

    private func cell(_ book: Book) -> some View {
        VStack(alignment: .leading, spacing: 5) {
            CoverView(book: book)
            Text(book.title).font(.caption).lineLimit(2)
            if book.overallProgress > 0.005 {
                Text("\(Int(book.overallProgress * 100))%").font(.caption2).foregroundColor(.secondary)
            }
        }
        .contentShape(Rectangle())
        .onTapGesture { library.open(book) }
        .contextMenu {
            Button(role: .destructive) { library.delete(book) } label: {
                Label("Delete", systemImage: "trash")
            }
        }
    }
}
