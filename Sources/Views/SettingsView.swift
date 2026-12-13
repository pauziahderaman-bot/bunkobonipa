import SwiftUI

struct ReaderSettingsForm: View {
    @AppStorage(Keys.theme) private var theme = "auto"
    @AppStorage(Keys.fontScale) private var fontScale = 100
    @AppStorage(Keys.lineHeight) private var lineHeight = 0.0
    @AppStorage(Keys.font) private var font = "book"

    var body: some View {
        Picker("Theme", selection: $theme) {
            Text("Auto").tag("auto")
            Text("Light").tag("light")
            Text("Sepia").tag("sepia")
            Text("Dark").tag("dark")
        }
        .pickerStyle(.segmented)

        Stepper("Text size: \(fontScale)%", value: $fontScale, in: 60...240, step: 10)

        Picker("Line spacing", selection: $lineHeight) {
            Text("Book default").tag(0.0)
            Text("Tight").tag(1.4)
            Text("Normal").tag(1.7)
            Text("Loose").tag(2.0)
        }

        Picker("Font", selection: $font) {
            Text("Book default").tag("book")
            Text("Sans").tag("sans")
            Text("Serif").tag("serif")
            Text("Mincho (明朝)").tag("mincho")
        }
    }
}

struct SettingsView: View {
    @AppStorage(Keys.catalogURL) private var catalogURL = Defaults.catalogURL
    @EnvironmentObject var library: LibraryStore
    @State private var confirmDelete = false

    var body: some View {
        NavigationView {
            Form {
                Section(header: Text("Catalog"),
                        footer: Text("Any OPDS 1.x catalog URL works. Changing it reloads the Browse tab.")) {
                    TextField("OPDS URL", text: $catalogURL)
                        .keyboardType(.URL)
                        .textInputAutocapitalization(.never)
                        .disableAutocorrection(true)
                    Button("Reset to default") { catalogURL = Defaults.catalogURL }
                }

                Section(header: Text("Reader")) {
                    ReaderSettingsForm()
                }

                Section(header: Text("Storage")) {
                    Text("\(library.books.count) book(s) in library")
                    Button("Delete all books", role: .destructive) { confirmDelete = true }
                }

                Section(header: Text("About")) {
                    Text("Unofficial EPUB reader and OPDS catalog client.")
                        .font(.footnote).foregroundColor(.secondary)
                }
            }
            .navigationTitle("Settings")
            .confirmationDialog("Delete every downloaded book?", isPresented: $confirmDelete,
                                titleVisibility: .visible) {
                Button("Delete all", role: .destructive) { library.deleteAll() }
                Button("Cancel", role: .cancel) {}
            }
        }
        .navigationViewStyle(.stack)
    }
}
