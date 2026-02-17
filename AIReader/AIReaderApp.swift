//
//  AIReaderApp.swift
//  AIReader
//
//  Created by Giada Lanzalaco on 3/1/26.
//
//  Main app entry point. Sets up SwiftData container and displays LibraryView.
//  Handles migration for books with legacy absolute paths.
//

import SwiftUI
import SwiftData

@main
struct AIReaderApp: App {
    let modelContainer: ModelContainer

    init() {
        do {
            modelContainer = try ModelContainer(for: Book.self, Chapter.self, TrailerCache.self, ChapterMapCache.self)
            // Run migration for any books with absolute paths
            migrateAbsolutePathsIfNeeded(context: modelContainer.mainContext)
        } catch {
            fatalError("Failed to initialize model container: \(error)")
        }
    }

    var body: some Scene {
        WindowGroup {
            LibraryView()
        }
        .modelContainer(modelContainer)
    }

    /// Migrates old books that stored absolute paths to use just the folder name
    private func migrateAbsolutePathsIfNeeded(context: ModelContext) {
        let descriptor = FetchDescriptor<Book>()
        guard let books = try? context.fetch(descriptor) else { return }

        var needsSave = false
        for book in books {
            // If bookFolderName starts with "/" it's still an absolute path
            if book.bookFolderName.hasPrefix("/") {
                // Extract just the folder name (last path component)
                let url = URL(fileURLWithPath: book.bookFolderName)
                let folderName = url.lastPathComponent
                book.bookFolderName = folderName
                needsSave = true
                print("📦 Migrated book '\(book.title)' to folder name: \(folderName)")
            }
        }

        if needsSave {
            try? context.save()
        }
    }
}
