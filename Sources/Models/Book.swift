import Foundation

struct SpineItem: Codable, Equatable {
    var href: String          // path relative to the book folder (percent-decoded)
}

struct TOCItem: Codable, Equatable {
    var title: String
    var spineIndex: Int
    var fragment: String?
    var level: Int
}

struct Book: Identifiable, Codable, Equatable {
    var id: String            // also the folder name
    var title: String
    var author: String
    var coverFile: String?    // relative to the book folder
    var spine: [SpineItem]
    var toc: [TOCItem]
    var rtl: Bool
    var addedAt: Date
    var sourceID: String?     // OPDS entry id, used to detect "already downloaded"
    var lastChapter: Int = 0
    var lastProgress: Double = 0
    var lastReadAt: Date?

    var overallProgress: Double {
        guard !spine.isEmpty else { return 0 }
        return min(1, (Double(lastChapter) + lastProgress) / Double(spine.count))
    }
}
