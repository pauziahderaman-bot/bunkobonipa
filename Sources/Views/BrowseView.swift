import SwiftUI

struct BrowseRootView: View {
    @AppStorage(Keys.catalogURL) private var catalogURL = Defaults.catalogURL

    var body: some View {
        NavigationView {
            if let url = URL(string: catalogURL.trimmingCharacters(in: .whitespaces)), url.scheme != nil {
                FeedView(url: url, titleOverride: nil).id(catalogURL)
            } else {
                Text("Invalid catalog URL. Check Settings.").foregroundColor(.secondary)
            }
        }
        .navigationViewStyle(.stack)
    }
}

struct FeedView: View {
    @StateObject private var model: FeedModel
    @EnvironmentObject var library: LibraryStore
    @State private var query = ""
    private let titleOverride: String?

    init(url: URL, titleOverride: String?) {
        _model = StateObject(wrappedValue: FeedModel(url: url))
        self.titleOverride = titleOverride
    }

    private var displayed: [OPDSEntry] {
        if model.supportsSearch || query.isEmpty { return model.entries }
        return model.entries.filter { $0.title.localizedCaseInsensitiveContains(query) }
    }

    var body: some View {
        List {
            ForEach(Array(displayed.enumerated()), id: \.offset) { idx, entry in
                row(entry)
                    .onAppear {
                        if idx >= displayed.count - 3 { Task { await model.loadMore() } }
                    }
            }
            if model.isLoading {
                HStack { Spacer(); ProgressView(); Spacer() }
            }
            if let e = model.error {
                VStack(spacing: 8) {
                    Text(e).foregroundColor(.red).font(.footnote).multilineTextAlignment(.center)
                    Button("Retry") { Task { await model.reload() } }
                }
                .frame(maxWidth: .infinity)
            }
        }
        .listStyle(.plain)
        .navigationTitle(titleOverride ?? (model.title.isEmpty ? "Catalog" : model.title))
        .navigationBarTitleDisplayMode(.inline)
        .searchable(text: $query, placement: .navigationBarDrawer(displayMode: .always), prompt: "Search")
        .onSubmit(of: .search) { Task { await model.search(query) } }
        .onChange(of: query) { q in
            if q.isEmpty && model.searchActive { Task { await model.search("") } }
        }
        .task { await model.loadIfNeeded() }
        .refreshable { await model.reload() }
    }

    @ViewBuilder
    private func row(_ entry: OPDSEntry) -> some View {
        if entry.isBook {
            NavigationLink(destination: BookDetailView(entry: entry)) {
                EntryRow(entry: entry, icon: nil, inLibrary: library.book(forSource: entry.sourceKey) != nil)
            }
        } else if let url = entry.navURL {
            NavigationLink(destination: FeedView(url: url, titleOverride: entry.title)) {
                EntryRow(entry: entry, icon: "folder", inLibrary: false)
            }
        } else {
            Text(entry.title)
        }
    }
}

struct EntryRow: View {
    let entry: OPDSEntry
    let icon: String?
    let inLibrary: Bool

    var body: some View {
        HStack(spacing: 12) {
            thumb
            VStack(alignment: .leading, spacing: 3) {
                Text(entry.title).font(.subheadline.weight(.semibold)).lineLimit(2)
                if !entry.authors.isEmpty {
                    Text(entry.authors.joined(separator: ", ")).font(.caption).foregroundColor(.secondary).lineLimit(1)
                } else if !entry.category.isEmpty {
                    Text(entry.category).font(.caption).foregroundColor(.secondary).lineLimit(1)
                } else if !entry.summary.isEmpty && icon != nil {
                    Text(entry.summary).font(.caption).foregroundColor(.secondary).lineLimit(2)
                }
                if inLibrary {
                    Label("In library", systemImage: "checkmark.circle.fill")
                        .font(.caption2).foregroundColor(.green)
                }
            }
        }
        .padding(.vertical, 2)
    }

    @ViewBuilder private var thumb: some View {
        if let url = entry.thumbURL {
            AsyncImage(url: url) { phase in
                switch phase {
                case .success(let img): img.resizable().scaledToFill()
                default: Color.secondary.opacity(0.15)
                }
            }
            .frame(width: 46, height: 68)
            .clipped()
            .cornerRadius(4)
        } else if let icon = icon {
            Image(systemName: icon).font(.title3).frame(width: 46, height: 46).foregroundColor(.accentColor)
        }
    }
}

struct BookDetailView: View {
    let entry: OPDSEntry
    @EnvironmentObject var library: LibraryStore
    @State private var progress: Double?
    @State private var importing = false
    @State private var errorText: String?

    private var existing: Book? { library.book(forSource: entry.sourceKey) }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                HStack(alignment: .top, spacing: 16) {
                    AsyncImage(url: entry.coverURL) { phase in
                        switch phase {
                        case .success(let img): img.resizable().scaledToFill()
                        default: Color.secondary.opacity(0.15)
                        }
                    }
                    .frame(width: 120, height: 180)
                    .clipped()
                    .cornerRadius(6)

                    VStack(alignment: .leading, spacing: 6) {
                        Text(entry.title).font(.title3.bold())
                        if !entry.authors.isEmpty {
                            Text(entry.authors.joined(separator: ", ")).foregroundColor(.secondary)
                        }
                        if !entry.category.isEmpty {
                            Text(entry.category).font(.footnote).foregroundColor(.secondary)
                        }
                        if let series = entry.seriesURL {
                            NavigationLink(destination: FeedView(url: series, titleOverride: "Series")) {
                                Label("View series", systemImage: "rectangle.stack").font(.subheadline)
                            }
                        }
                    }
                }

                actions

                if let e = errorText {
                    Text(e).font(.footnote).foregroundColor(.red)
                }
                if !entry.summary.isEmpty {
                    Text(entry.summary).font(.body)
                }
            }
            .padding()
        }
        .navigationTitle("Details")
        .navigationBarTitleDisplayMode(.inline)
    }

    @ViewBuilder private var actions: some View {
        if let book = existing {
            VStack(alignment: .leading, spacing: 10) {
                Button { library.open(book) } label: {
                    Label("Read", systemImage: "book").frame(maxWidth: .infinity)
                }
                .buttonStyle(.borderedProminent)
                Button(role: .destructive) { library.delete(book) } label: {
                    Label("Remove from library", systemImage: "trash")
                }
            }
        } else if let link = entry.epub {
            if let p = progress {
                VStack(alignment: .leading, spacing: 6) {
                    ProgressView(value: p)
                    Text(importing ? "Importing…" : "Downloading… \(Int(p * 100))%")
                        .font(.caption).foregroundColor(.secondary)
                }
            } else {
                Button { Task { await download(link) } } label: {
                    Label("Download EPUB", systemImage: "arrow.down.circle").frame(maxWidth: .infinity)
                }
                .buttonStyle(.borderedProminent)
            }
        } else {
            let formats = entry.acquisitions.map { $0.type.isEmpty ? $0.url.pathExtension : $0.type }
            Text("No EPUB available" + (formats.isEmpty ? "." : " (found: \(formats.joined(separator: ", ")))."))
                .foregroundColor(.secondary)
        }
    }

    @MainActor
    private func download(_ link: OPDSLink) async {
        errorText = nil
        importing = false
        progress = 0
        do {
            let dl = Downloader { p in
                DispatchQueue.main.async { self.progress = p }
            }
            let tmp = try await dl.download(link.url)
            progress = 1
            importing = true
            defer { try? FileManager.default.removeItem(at: tmp) }
            _ = try await library.importEPUB(from: tmp, sourceID: entry.sourceKey)
        } catch {
            errorText = error.localizedDescription
        }
        progress = nil
        importing = false
    }
}
