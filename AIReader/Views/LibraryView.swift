import SwiftUI
import SwiftData

struct LibraryView: View {
    @Environment(\.modelContext) private var modelContext
    @Query(sort: \Book.dateAdded, order: .reverse) private var books: [Book]
    
    @State private var isImporting = false
    @State private var isLoading = false
    @State private var errorMessage: String?
    @State private var showError = false
    
    private let parser = EPUBParser()
    
    private let columns = [
        GridItem(.adaptive(minimum: 150, maximum: 180), spacing: 20)
    ]
    
    var body: some View {
        NavigationStack {
            Group {
                if books.isEmpty {
                    emptyLibraryView
                } else {
                    bookGridView
                }
            }
            .navigationTitle("Library")
            .toolbar {
                ToolbarItem(placement: .primaryAction) {
                    Button { isImporting = true } label: {
                        Image(systemName: "plus")
                    }
                }
            }
            .fileImporter(
                isPresented: $isImporting,
                allowedContentTypes: [.epub],
                allowsMultipleSelection: false
            ) { result in
                handleFileImport(result)
            }
            .overlay {
                if isLoading { loadingOverlay }
            }
            .alert("Error", isPresented: $showError) {
                Button("OK", role: .cancel) { }
            } message: {
                Text(errorMessage ?? "Unknown error")
            }
        }
    }
    
    private var emptyLibraryView: some View {
        ContentUnavailableView {
            Label("No Books", systemImage: "book.closed")
        } description: {
            Text("Tap + to import an EPUB file")
        } actions: {
            Button("Import EPUB") { isImporting = true }
                .buttonStyle(.borderedProminent)
        }
    }
    
    private var bookGridView: some View {
        ScrollView {
            LazyVGrid(columns: columns, spacing: 20) {
                ForEach(books) { book in
                    NavigationLink(destination: BookDetailView(book: book)) {
                        BookCoverView(book: book)
                    }
                    .contextMenu {
                        Button(role: .destructive) {
                            deleteBook(book)
                        } label: {
                            Label("Delete", systemImage: "trash")
                        }
                    }
                }
            }
            .padding()
        }
    }
    
    private var loadingOverlay: some View {
        ZStack {
            Color.black.opacity(0.3).ignoresSafeArea()
            VStack(spacing: 16) {
                ProgressView().scaleEffect(1.5)
                Text("Importing...").font(.headline)
            }
            .padding(32)
            .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 16))
        }
    }
    
    private func handleFileImport(_ result: Result<[URL], Error>) {
        switch result {
        case .success(let urls):
            guard let url = urls.first else { return }
            importEPUB(from: url)
        case .failure(let error):
            errorMessage = error.localizedDescription
            showError = true
        }
    }
    
    private func importEPUB(from url: URL) {
        isLoading = true
        
        Task {
            do {
                guard url.startAccessingSecurityScopedResource() else {
                    throw EPUBParser.ParserError.invalidEPUB("Cannot access file")
                }
                defer { url.stopAccessingSecurityScopedResource() }
                
                let tempURL = FileManager.default.temporaryDirectory.appendingPathComponent(url.lastPathComponent)
                if FileManager.default.fileExists(atPath: tempURL.path) {
                    try FileManager.default.removeItem(at: tempURL)
                }
                try FileManager.default.copyItem(at: url, to: tempURL)
                
                let parsed = try await parser.parse(epubURL: tempURL)
                try? FileManager.default.removeItem(at: tempURL)
                
                let book = Book(
                    title: parsed.title,
                    author: parsed.author,
                    coverImagePath: parsed.coverImagePath,
                    bookFolderName: parsed.bookFolderName,
                    contentRootPath: parsed.contentRootPath,
                    language: parsed.language,
                    languageSource: parsed.languageSource
                )
                
                for parsedChapter in parsed.chapters {
                    let chapter = Chapter(
                        title: parsedChapter.title,
                        order: parsedChapter.order,
                        spineItems: parsedChapter.spineItems,
                        isVisible: isMainChapterContent(title: parsedChapter.title)
                    )
                    book.chapters.append(chapter)
                }
                
                await MainActor.run {
                    modelContext.insert(book)
                    isLoading = false
                }
            } catch {
                await MainActor.run {
                    errorMessage = error.localizedDescription
                    showError = true
                    isLoading = false
                }
            }
        }
    }
    
    private func deleteBook(_ book: Book) {
        try? parser.deleteBook(at: book.baseURL)
        modelContext.delete(book)
    }

    /// Determines if a chapter title represents main content (chapters) vs front/back matter
    private func isMainChapterContent(title: String) -> Bool {
        let lowercased = title.lowercased().trimmingCharacters(in: .whitespacesAndNewlines)

        // Front matter keywords (hide by default)
        let frontMatter = [
            "cover", "title page", "titlepage", "half title", "halftitle",
            "copyright", "rights", "legal",
            "dedication", "epigraph",
            "table of contents", "contents", "toc",
            "foreword", "preface", "acknowledgment", "acknowledgement",
            "introduction", "intro", "prologue",
            "about the author", "author's note", "author note",
            "also by", "other books", "books by",
            "praise for", "reviews",
            "frontmatter", "front matter"
        ]

        // Back matter keywords (hide by default)
        let backMatter = [
            "epilogue", "afterword", "postscript",
            "appendix", "appendices",
            "notes", "endnotes", "footnotes", "references",
            "bibliography", "sources", "works cited",
            "glossary", "index", "indices",
            "about the author", "author bio", "biography",
            "colophon", "credits",
            "excerpt", "preview", "sneak peek",
            "backmatter", "back matter"
        ]

        // Check if title matches front/back matter
        for keyword in frontMatter + backMatter {
            if lowercased == keyword || lowercased.hasPrefix(keyword + " ") || lowercased.hasSuffix(" " + keyword) {
                return false
            }
            // Also check if title contains the keyword as a standalone word
            if lowercased.contains(keyword) && keyword.count > 4 {
                return false
            }
        }

        // Main content indicators (show by default)
        // - Starts with "chapter" or "part"
        // - Is a number (1, 2, 3...)
        // - Is a roman numeral (I, II, III, IV, V...)
        // - Contains "chapter" followed by number

        let mainContentPatterns = [
            "chapter", "part", "book", "section", "act", "scene"
        ]

        for pattern in mainContentPatterns {
            if lowercased.hasPrefix(pattern) {
                return true
            }
        }

        // Check for standalone numbers (1, 2, 3, etc.)
        if let _ = Int(lowercased) {
            return true
        }

        // Check for roman numerals (I, II, III, IV, V, VI, VII, VIII, IX, X, etc.)
        let romanNumeralPattern = "^[ivxlcdm]+$"
        if lowercased.range(of: romanNumeralPattern, options: .regularExpression) != nil {
            return true
        }

        // Check for "Chapter X" or "X." patterns
        let chapterNumberPattern = "^(chapter|part)?\\s*\\d+|^\\d+\\."
        if lowercased.range(of: chapterNumberPattern, options: .regularExpression) != nil {
            return true
        }

        // Default: assume it's main content if we can't determine otherwise
        // This handles creative chapter titles like "The Boy Who Lived", "A Long-Expected Party"
        return true
    }
}

// MARK: - Book Cover View (unchanged)

struct BookCoverView: View {
    let book: Book
    
    var body: some View {
        VStack(spacing: 8) {
            coverImage
                .frame(width: 120, height: 180)
                .clipShape(RoundedRectangle(cornerRadius: 8))
                .shadow(radius: 4)
            
            Text(book.title)
                .font(.caption)
                .fontWeight(.medium)
                .lineLimit(2)
                .multilineTextAlignment(.center)
                .foregroundStyle(.primary)
            
            Text(book.author)
                .font(.caption2)
                .foregroundStyle(.secondary)
                .lineLimit(1)
        }
        .frame(width: 150)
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
                VStack {
                    Image(systemName: "book.closed.fill")
                        .font(.largeTitle)
                        .foregroundStyle(.white.opacity(0.8))
                    Text(book.title)
                        .font(.caption2)
                        .fontWeight(.medium)
                        .foregroundStyle(.white)
                        .multilineTextAlignment(.center)
                        .padding(.horizontal, 8)
                        .lineLimit(3)
                }
            }
        }
    }
}

#Preview {
    LibraryView()
        .modelContainer(for: [Book.self, Chapter.self], inMemory: true)
}

