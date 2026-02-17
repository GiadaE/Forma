//
//  TrailerCache.swift
//  AIReader
//
//  SwiftData model for caching generated chapter trailers.
//

import Foundation
import SwiftData

@Model
final class TrailerCache {
    /// Composite key: chapterId + style (e.g., "uuid_professor")
    @Attribute(.unique) var cacheKey: String

    /// The chapter's UUID as string
    var chapterId: String

    /// The trailer style
    var style: String

    /// The generated trailer text
    var trailerText: String

    /// When the trailer was generated
    var generatedAt: Date

    init(chapterId: String, style: TrailerStyle, trailerText: String, generatedAt: Date = Date()) {
        self.cacheKey = "\(chapterId)_\(style.rawValue)"
        self.chapterId = chapterId
        self.style = style.rawValue
        self.trailerText = trailerText
        self.generatedAt = generatedAt
    }

    static func cacheKey(for chapterId: String, style: TrailerStyle) -> String {
        "\(chapterId)_\(style.rawValue)"
    }
}
