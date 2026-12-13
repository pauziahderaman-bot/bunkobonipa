import SwiftUI
import UIKit
import ImageIO

enum ImageLoader {
    static func thumbnail(path: String, maxPixel: Int) -> UIImage? {
        let url = URL(fileURLWithPath: path)
        guard let src = CGImageSourceCreateWithURL(url as CFURL, nil) else { return nil }
        let opts: [CFString: Any] = [
            kCGImageSourceCreateThumbnailFromImageAlways: true,
            kCGImageSourceCreateThumbnailWithTransform: true,
            kCGImageSourceThumbnailMaxPixelSize: maxPixel
        ]
        guard let cg = CGImageSourceCreateThumbnailAtIndex(src, 0, opts as CFDictionary) else { return nil }
        return UIImage(cgImage: cg)
    }
}

struct CoverView: View {
    let book: Book
    @EnvironmentObject var library: LibraryStore
    @State private var image: UIImage?

    var body: some View {
        Color.secondary.opacity(0.15)
            .aspectRatio(2.0 / 3.0, contentMode: .fit)
            .overlay(content)
            .clipped()
            .cornerRadius(6)
            .task(id: book.id) {
                guard let rel = book.coverFile else { return }
                let path = library.dir(for: book).appendingPathComponent(rel).path
                image = await Task.detached(priority: .utility) {
                    ImageLoader.thumbnail(path: path, maxPixel: 400)
                }.value
            }
    }

    @ViewBuilder private var content: some View {
        if let image = image {
            Image(uiImage: image).resizable().scaledToFill()
        } else {
            Image(systemName: "book.closed").font(.largeTitle).foregroundColor(.secondary)
        }
    }
}
