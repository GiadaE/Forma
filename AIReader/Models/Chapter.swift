//
//  Chapter.swift
//
//  SwiftData model for a chapter. Stores title, order, visibility,
//  and spine items (EPUB hrefs) that define the chapter's content.
//

import Foundation
import SwiftData

@Model
final class Chapter {
    var id: UUID
    var title: String
    var order: Int
    
    /// We store:
    /// - spineItems[0] = current href (may include #anchor)
    /// - spineItems[1] = next href boundary (may include #anchor) if available
    var spineItems: [String]
    
    /// You can hide front-matter if you want; keep true by default
    var isVisible: Bool
    
    init(
        id: UUID = UUID(),
        title: String,
        order: Int,
        spineItems: [String],
        isVisible: Bool = true
    ) {
        self.id = id
        self.title = title
        self.order = order
        self.spineItems = spineItems
        self.isVisible = isVisible
    }
}

