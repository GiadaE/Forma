//
//  TOCEditorView.swift
//  AIReader
//
//  Created by Giada Lanzalaco on 3/1/26.
//

import SwiftUI
import SwiftData

struct TOCEditorView: View {
    @Environment(\.dismiss) private var dismiss
    @Bindable var book: Book

    var body: some View {
        NavigationStack {
            List {
                Section {
                    ForEach(book.allChaptersSorted) { chapter in
                        ChapterToggleRow(chapter: chapter)
                    }
                } header: {
                    Text("Toggle chapters to show or hide them in the reader")
                } footer: {
                    Text("\(book.visibleChapters.count) of \(book.chapters.count) chapters visible")
                }

                Section {
                    Button("Show All") {
                        setAllChaptersVisibility(true)
                    }

                    Button("Hide All") {
                        setAllChaptersVisibility(false)
                    }
                }
            }
            .navigationTitle("Filter Chapters")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("Done") {
                        dismiss()
                    }
                }
            }
        }
    }

    private func setAllChaptersVisibility(_ visible: Bool) {
        for chapter in book.chapters {
            chapter.isVisible = visible
        }
    }
}

// MARK: - Chapter Toggle Row

struct ChapterToggleRow: View {
    @Bindable var chapter: Chapter

    var body: some View {
        Toggle(isOn: $chapter.isVisible) {
            VStack(alignment: .leading, spacing: 2) {
                Text(chapter.title)
                    .font(.body)
                    .foregroundStyle(chapter.isVisible ? .primary : .secondary)

                if chapter.spineItems.count > 1 {
                    Text("\(chapter.spineItems.count) parts")
                        .font(.caption)
                        .foregroundStyle(.tertiary)
                }
            }
        }
    }
}

#Preview {
    TOCEditorView(book: Book(
        title: "Sample Book",
        author: "Sample Author",
        bookFolderName: "preview-book"
    ))
    .modelContainer(for: [Book.self, Chapter.self], inMemory: true)
}
