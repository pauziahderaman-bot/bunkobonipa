import SwiftUI

struct ReaderView: View {
    @EnvironmentObject var library: LibraryStore
    @Environment(\.colorScheme) private var scheme
    @Environment(\.scenePhase) private var scenePhase

    @AppStorage(Keys.theme) private var theme = "auto"
    @AppStorage(Keys.fontScale) private var fontScale = 100
    @AppStorage(Keys.lineHeight) private var lineHeight = 0.0
    @AppStorage(Keys.font) private var font = "book"

    @StateObject private var model: ReaderModel
    @State private var panel: Panel?

    enum Panel: String, Identifiable {
        case toc, settings
        var id: String { rawValue }
    }

    init(book: Book, rootDir: URL) {
        _model = StateObject(wrappedValue: ReaderModel(book: book, rootDir: rootDir))
    }

    private var effectiveTheme: String {
        theme == "auto" ? (scheme == .dark ? "dark" : "light") : theme
    }

    private var preferred: ColorScheme? {
        switch theme {
        case "light", "sepia": return .light
        case "dark": return .dark
        default: return nil
        }
    }

    private var currentStyle: ReaderStyle {
        let p = Theme.palette(effectiveTheme)
        return ReaderStyle(bg: p.bg, fg: p.fg, link: p.link, fontScale: fontScale,
                           lineHeight: lineHeight, font: Theme.fontCSS(font),
                           hasNext: model.chapter + 1 < model.book.spine.count)
    }

    var body: some View {
        let style = currentStyle
        ZStack {
            Color(hex: style.bg).ignoresSafeArea()
            ReaderWebView(model: model, style: style)
            VStack(spacing: 0) {
                if model.showChrome { topBar }
                Spacer()
                if model.showChrome { bottomBar }
            }
        }
        .preferredColorScheme(preferred)
        .statusBar(hidden: !model.showChrome)
        .sheet(item: $panel) { p in
            switch p {
            case .toc: tocSheet
            case .settings: settingsSheet
            }
        }
        .onAppear {
            let id = model.book.id
            model.onSave = { chapter, progress in
                library.saveProgress(bookID: id, chapter: chapter, progress: progress)
            }
        }
        .onDisappear { model.flush() }
        .onChange(of: scenePhase) { phase in
            if phase != .active { model.flush() }
        }
    }

    private var topBar: some View {
        HStack(spacing: 20) {
            Button {
                model.flush()
                library.openBook = nil
            } label: {
                Image(systemName: "xmark").font(.system(size: 17, weight: .semibold))
            }
            Text(model.book.title)
                .font(.subheadline.weight(.semibold))
                .lineLimit(1)
                .frame(maxWidth: .infinity)
            Button { panel = .toc } label: { Image(systemName: "list.bullet") }
            Button { panel = .settings } label: { Image(systemName: "textformat.size") }
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 12)
        .background(.ultraThinMaterial)
    }

    private var bottomBar: some View {
        HStack {
            Button { model.prev() } label: { Image(systemName: "chevron.left") }
                .disabled(model.chapter <= 0)
            Spacer()
            VStack(spacing: 2) {
                Text(model.chapterTitle).font(.footnote.weight(.medium)).lineLimit(1)
                Text("\(model.overallPercent)% of book").font(.caption2).foregroundColor(.secondary)
            }
            Spacer()
            Button { model.next() } label: { Image(systemName: "chevron.right") }
                .disabled(model.chapter + 1 >= model.book.spine.count)
        }
        .font(.system(size: 18, weight: .semibold))
        .padding(.horizontal, 20)
        .padding(.vertical, 12)
        .background(.ultraThinMaterial)
    }

    private var tocSheet: some View {
        NavigationView {
            List {
                if model.book.toc.isEmpty {
                    ForEach(0..<model.book.spine.count, id: \.self) { i in
                        Button("Section \(i + 1)") {
                            model.go(to: i)
                            panel = nil
                        }
                    }
                } else {
                    ForEach(Array(model.book.toc.enumerated()), id: \.offset) { _, item in
                        Button {
                            model.go(to: item.spineIndex, fragment: item.fragment)
                            panel = nil
                        } label: {
                            Text(item.title)
                                .foregroundColor(.primary)
                                .padding(.leading, CGFloat(item.level) * 14)
                        }
                    }
                }
            }
            .navigationTitle("Contents")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) { Button("Done") { panel = nil } }
            }
        }
    }

    private var settingsSheet: some View {
        NavigationView {
            Form { ReaderSettingsForm() }
                .navigationTitle("Reading")
                .navigationBarTitleDisplayMode(.inline)
                .toolbar {
                    ToolbarItem(placement: .confirmationAction) { Button("Done") { panel = nil } }
                }
        }
    }
}
