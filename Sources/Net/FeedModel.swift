import Foundation

final class FeedModel: ObservableObject {
    let baseURL: URL
    @Published var title = ""
    @Published var entries: [OPDSEntry] = []
    @Published var isLoading = false
    @Published var error: String?
    @Published var supportsSearch = false

    private(set) var searchActive = false
    private var nextURL: URL?
    private var searchTemplate: String?
    private var searchDescription: URL?
    private var loaded = false

    init(url: URL) {
        baseURL = url
    }

    @MainActor
    func loadIfNeeded() async {
        if !loaded { await reload() }
    }

    @MainActor
    func reload() async {
        isLoading = true
        error = nil
        do {
            let feed = try await OPDSClient.fetchFeed(baseURL)
            title = feed.title
            entries = feed.entries
            nextURL = feed.next
            searchTemplate = feed.searchTemplate
            searchDescription = feed.searchDescriptionURL
            supportsSearch = feed.searchTemplate != nil || feed.searchDescriptionURL != nil
            searchActive = false
            loaded = true
        } catch {
            self.error = error.localizedDescription
        }
        isLoading = false
    }

    @MainActor
    func loadMore() async {
        guard let next = nextURL, !isLoading else { return }
        isLoading = true
        do {
            let feed = try await OPDSClient.fetchFeed(next)
            let known = Set(entries.map { $0.id })
            entries.append(contentsOf: feed.entries.filter { !known.contains($0.id) })
            nextURL = feed.next
        } catch {
            self.error = error.localizedDescription
            nextURL = nil
        }
        isLoading = false
    }

    @MainActor
    func search(_ query: String) async {
        let q = query.trimmingCharacters(in: .whitespacesAndNewlines)
        if q.isEmpty { await reload(); return }
        guard supportsSearch else { return }
        isLoading = true
        error = nil
        do {
            var template = searchTemplate
            if template == nil, let desc = searchDescription {
                let (data, finalURL) = try await OPDSClient.fetchData(desc)
                let p = OpenSearchParser()
                p.parse(data)
                template = p.template.map { OPDSParser.absolutize($0, base: finalURL) }
                searchTemplate = template
            }
            guard let t = template, let url = OPDSClient.searchURL(template: t, query: q) else {
                throw OPDSError.noSearch
            }
            let feed = try await OPDSClient.fetchFeed(url)
            entries = feed.entries
            nextURL = feed.next
            searchActive = true
        } catch {
            self.error = error.localizedDescription
        }
        isLoading = false
    }
}
