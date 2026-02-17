//
//  BookDetailView.swift
//  AIReader
//
//  Created by Giada Lanzalaco on 3/1/26.
//

import SwiftUI
import SwiftData

struct BookDetailView: View {
    @Bindable var book: Book
    @State private var showTOCEditor = false
    @Query private var allCaches: [ChapterMapCache]

    var body: some View {
        VStack(spacing: 0) {
            // Book header
            bookHeader
                .padding()
                .background(Color(.systemBackground))

            Divider()

            // Chapter list (visible chapters only)
            chapterList
        }
        .navigationTitle(book.title)
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .primaryAction) {
                Button {
                    showTOCEditor = true
                } label: {
                    Image(systemName: "line.3.horizontal.decrease.circle")
                }
            }
        }
        .sheet(isPresented: $showTOCEditor) {
            TOCEditorView(book: book)
        }
    }

    private var bookHeader: some View {
        HStack(spacing: 16) {
            // Cover image
            coverImage
                .frame(width: 80, height: 120)
                .clipShape(RoundedRectangle(cornerRadius: 8))
                .shadow(radius: 4)

            // Book info
            VStack(alignment: .leading, spacing: 4) {
                Text(book.title)
                    .font(.headline)
                    .lineLimit(2)

                Text(book.author)
                    .font(.subheadline)
                    .foregroundStyle(.secondary)

                Spacer()

                Text("\(book.visibleChapters.count) of \(book.chapters.count) chapters visible")
                    .font(.caption)
                    .foregroundStyle(.tertiary)
            }

            Spacer()
        }
        .frame(height: 120)
    }

    @ViewBuilder
    private var coverImage: some View {
        if let coverURL = book.coverImageURL,
           let imageData = try? Data(contentsOf: coverURL),
           let uiImage = UIImage(data: imageData) {
            Image(uiImage: uiImage)
                .resizable()
                .aspectRatio(contentMode: .fill)
        } else {
            ZStack {
                LinearGradient(
                    colors: [.blue.opacity(0.6), .purple.opacity(0.6)],
                    startPoint: .topLeading,
                    endPoint: .bottomTrailing
                )
                Image(systemName: "book.closed.fill")
                    .font(.title)
                    .foregroundStyle(.white.opacity(0.8))
            }
        }
    }

    private var chapterList: some View {
        List {
            if book.visibleChapters.isEmpty {
                ContentUnavailableView {
                    Label("No Visible Chapters", systemImage: "eye.slash")
                } description: {
                    Text("Tap the filter icon to show chapters")
                }
            } else {
                ForEach(book.visibleChapters) { chapter in
                    NavigationLink(destination: ReaderView(book: book, startChapter: chapter)) {
                        ChapterRowView(chapter: chapter, cache: cacheFor(chapter))
                    }
                }
            }
        }
        .listStyle(.plain)
    }

    /// Find the cache for a specific chapter
    private func cacheFor(_ chapter: Chapter) -> ChapterMapCache? {
        let chapterId = chapter.id.uuidString
        return allCaches.first { $0.chapterId == chapterId }
    }
}

// MARK: - Chapter Row View

struct ChapterRowView: View {
    let chapter: Chapter
    let cache: ChapterMapCache?

    // Colors matching ReaderView
    private let greenColor = Color(red: 76/255, green: 175/255, blue: 80/255)    // #4CAF50
    private let orangeColor = Color(red: 245/255, green: 124/255, blue: 0/255)   // #F57C00

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(chapter.title)
                .font(.body)

            if let progress = progressInfo {
                HStack(spacing: 6) {
                    Image(systemName: progress.isCompleted ? "checkmark.circle.fill" : "book.fill")
                        .font(.caption)

                    Text(progress.text)
                        .font(.caption)
                        .fontWeight(.medium)
                }
                .foregroundStyle(progress.isCompleted ? .white : orangeColor)
                .padding(.horizontal, 10)
                .padding(.vertical, 5)
                .background(
                    Capsule()
                        .fill(progress.isCompleted ? greenColor : orangeColor.opacity(0.15))
                )
            }
        }
        .padding(.vertical, 4)
    }

    /// Returns progress info, or nil if not started
    private var progressInfo: (text: String, isCompleted: Bool)? {
        guard let cache = cache else {
            return nil
        }

        let totalSections = cache.sections.count
        let readCount = cache.readSections.count

        // No sections analyzed yet, or none read
        guard totalSections > 0, readCount > 0 else {
            return nil
        }

        // All sections read
        if readCount >= totalSections {
            return ("Completed", true)
        }

        // Partial progress
        return ("\(readCount)/\(totalSections) read", false)
    }
}

#Preview {
    NavigationStack {
        BookDetailView(book: Book(
            title: "Sample Book",
            author: "Sample Author",
            bookFolderName: "preview-book"
        ))
    }
    .modelContainer(for: [Book.self, Chapter.self, ChapterMapCache.self], inMemory: true)
}
