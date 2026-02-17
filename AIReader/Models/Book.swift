//
//  Book.swift
//
//  SwiftData model for a book. Stores title, author, language, cover path,
//  and chapter relationships. Computes file URLs at runtime.
//

import Foundation
import SwiftData

enum BookType: String, Codable {
    case fiction
    case nonFiction
    case unknown
}

@Model
final class Book {
    @Attribute(.unique) var id: UUID
    var title: String
    var author: String
    var coverImagePath: String?
    @Attribute(originalName: "basePath")
    var bookFolderName: String           // Just the folder name (e.g. "ABC123-UUID"), resolved at runtime
    var contentRootPath: String          // OPF directory relative to bookFolderName (e.g. "OEBPS", "OPS", or "")
    var dateAdded: Date
    var language: String?                // BCP-47 code: "en", "es", "it", "de", etc.
    var languageSource: String?          // "metadata" or "detected"
    var bookTypeRaw: String?             // "fiction", "nonFiction", or nil (unknown)

    @Relationship(deleteRule: .cascade)
    var chapters: [Chapter] = []

    init(
        id: UUID = UUID(),
        title: String,
        author: String,
        coverImagePath: String? = nil,
        bookFolderName: String,
        contentRootPath: String = "",
        dateAdded: Date = Date(),
        language: String? = nil,
        languageSource: String? = nil
    ) {
        self.id = id
        self.title = title
        self.author = author
        self.coverImagePath = coverImagePath
        self.bookFolderName = bookFolderName
        self.contentRootPath = contentRootPath
        self.dateAdded = dateAdded
        self.language = language
        self.languageSource = languageSource
    }
}

// MARK: - Convenience

extension Book {
    /// Documents/Books directory (resolved at runtime, always current container)
    private static var booksDirectory: URL {
        let documents = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)[0]
        return documents.appendingPathComponent("Books")
    }

    /// Full path to book folder (resolved at runtime)
    var baseURL: URL {
        Book.booksDirectory.appendingPathComponent(bookFolderName)
    }

    /// Where the OPF lives (and where hrefs should be resolved from)
    var contentRootURL: URL {
        guard !contentRootPath.isEmpty else { return baseURL }
        return baseURL.appendingPathComponent(contentRootPath)
    }

    var coverImageURL: URL? {
        guard let coverImagePath else { return nil }
        return baseURL.appendingPathComponent(coverImagePath)
    }

    var allChaptersSorted: [Chapter] {
        chapters.sorted { $0.order < $1.order }
    }

    /// If you have an `isVisible` flag on Chapter, filter here.
    /// If not, just return `allChaptersSorted`.
    var visibleChapters: [Chapter] {
        allChaptersSorted.filter { $0.isVisible }
    }

    /// Book type (fiction/non-fiction) as enum
    var bookType: BookType {
        get {
            guard let raw = bookTypeRaw else { return .unknown }
            return BookType(rawValue: raw) ?? .unknown
        }
        set {
            bookTypeRaw = newValue.rawValue
        }
    }
}
