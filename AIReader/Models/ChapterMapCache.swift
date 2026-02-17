//
//  ChapterMapCache.swift
//  AIReader
//
//  SwiftData model for caching chapter map analysis.
//

import Foundation
import SwiftData

@Model
final class ChapterMapCache {
    /// The chapter's UUID as string (cache key)
    @Attribute(.unique) var chapterId: String

    /// JSON-encoded sections data
    var sectionsData: Data

    /// When the analysis was generated
    var generatedAt: Date

    /// JSON-encoded set of read section indices (block indices)
    var readSectionsData: Data

    /// How many blocks have been analyzed (for progressive loading)
    var analyzedUpToIndex: Int

    /// Cached chapter overview summary (for Chapter Overview mode)
    var overviewSummary: String?

    init(chapterId: String, sections: [ChapterSection], generatedAt: Date = Date()) {
        self.chapterId = chapterId
        self.sectionsData = (try? JSONEncoder().encode(sections)) ?? Data()
        self.generatedAt = generatedAt
        self.readSectionsData = Data()
        self.analyzedUpToIndex = 0
        self.overviewSummary = nil
    }

    var sections: [ChapterSection] {
        get {
            (try? JSONDecoder().decode([ChapterSection].self, from: sectionsData)) ?? []
        }
        set {
            sectionsData = (try? JSONEncoder().encode(newValue)) ?? Data()
        }
    }

    /// Set of block indices that have been marked as read
    var readSections: Set<Int> {
        get {
            (try? JSONDecoder().decode(Set<Int>.self, from: readSectionsData)) ?? []
        }
        set {
            readSectionsData = (try? JSONEncoder().encode(newValue)) ?? Data()
        }
    }
}
