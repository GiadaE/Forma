//
//  ChapterTrailerSheet.swift
//  AIReader
//
//  Premium bottom sheet for displaying and generating chapter trailers.
//

import SwiftUI
import SwiftData

struct ChapterTrailerSheet: View {
    let chapter: Chapter
    let book: Book

    @Environment(\.dismiss) private var dismiss
    @Environment(\.modelContext) private var modelContext

    @State private var professorTrailer: String?
    @State private var cinematicTrailer: String?
    @State private var isGeneratingProfessor = false
    @State private var isGeneratingCinematic = false
    @State private var isDetectingBookType = false
    @State private var errorMessage: String?
    @State private var showContent = false

    private let apiService = ClaudeAPIService.shared

    private var isGenerating: Bool {
        isGeneratingProfessor || isGeneratingCinematic || isDetectingBookType
    }

    /// Which trailer to show based on book type
    private var trailerStyle: TrailerStyle {
        switch book.bookType {
        case .fiction:
            return .professor  // "The Hook"
        case .nonFiction:
            return .cinematic  // "The Insight"
        case .unknown:
            return .professor  // Default to Hook while detecting
        }
    }

    private var trailerTitle: String {
        trailerStyle == .professor ? "The Hook" : "The Insight"
    }

    private var currentTrailer: String? {
        trailerStyle == .professor ? professorTrailer : cinematicTrailer
    }

    private var isGeneratingCurrentTrailer: Bool {
        trailerStyle == .professor ? isGeneratingProfessor : isGeneratingCinematic
    }

    var body: some View {
        GeometryReader { geometry in
            ZStack {
                backgroundGradient

                VStack(spacing: 0) {
                    closeButton

                    if isGenerating && professorTrailer == nil && cinematicTrailer == nil {
                        Spacer()
                        generatingView
                        Spacer()
                    } else if let error = errorMessage, professorTrailer == nil {
                        Spacer()
                        errorView(error)
                        Spacer()
                    } else {
                        ScrollView(showsIndicators: false) {
                            VStack(spacing: 48) {
                                // Header
                                headerView
                                    .padding(.top, 20)

                                // Show single trailer based on book type
                                if let trailer = currentTrailer {
                                    trailerSection(
                                        title: trailerTitle,
                                        trailer: trailer,
                                        style: trailerStyle
                                    )
                                } else if isGeneratingCurrentTrailer {
                                    loadingSection(title: trailerTitle)
                                }
                            }
                            .padding(.bottom, 60)
                        }
                    }
                }
            }
        }
        .onAppear {
            checkCacheOrGenerate()
        }
    }

    // MARK: - Background

    private var backgroundGradient: some View {
        LinearGradient(
            colors: [
                Color(red: 0.12, green: 0.11, blue: 0.18),
                Color(red: 0.08, green: 0.07, blue: 0.12)
            ],
            startPoint: .top,
            endPoint: .bottom
        )
        .ignoresSafeArea()
    }

    // MARK: - Close Button

    private var closeButton: some View {
        HStack {
            Spacer()
            Button {
                dismiss()
            } label: {
                Image(systemName: "xmark")
                    .font(.system(size: 16, weight: .medium))
                    .foregroundStyle(.white.opacity(0.6))
                    .frame(width: 32, height: 32)
                    .background(.white.opacity(0.1))
                    .clipShape(Circle())
            }
        }
        .padding(.horizontal, 20)
        .padding(.top, 16)
    }

    // MARK: - Header

    private var headerView: some View {
        VStack(spacing: 6) {
            Text(book.title)
                .font(.system(size: 12, weight: .medium))
                .foregroundStyle(.white.opacity(0.4))
                .textCase(.uppercase)
                .tracking(1.5)

            Text(chapter.title)
                .font(.system(size: 20, weight: .medium, design: .serif))
                .foregroundStyle(.white)
                .multilineTextAlignment(.center)
        }
        .padding(.horizontal, 32)
    }

    // MARK: - Generating View

    private var generatingView: some View {
        VStack(spacing: 32) {
            AnimatedOrb()
                .frame(width: 120, height: 120)

            VStack(spacing: 12) {
                Text("Crafting your trailers")
                    .font(.system(size: 20, weight: .medium, design: .serif))
                    .foregroundStyle(.white)

                Text("Please wait a moment while we prepare\nsomething special for you")
                    .font(.system(size: 15))
                    .foregroundStyle(.white.opacity(0.5))
                    .multilineTextAlignment(.center)
                    .lineSpacing(4)
            }
        }
        .padding(.horizontal, 40)
    }

    // MARK: - Loading Section

    private func loadingSection(title: String) -> some View {
        VStack(spacing: 16) {
            Text(title)
                .font(.system(size: 11, weight: .semibold))
                .foregroundStyle(.white.opacity(0.3))
                .textCase(.uppercase)
                .tracking(2)

            ProgressView()
                .tint(.white.opacity(0.5))
                .scaleEffect(0.8)

            Text("Generating...")
                .font(.system(size: 13))
                .foregroundStyle(.white.opacity(0.4))
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, 32)
    }

    // MARK: - Trailer Section

    private func trailerSection(title: String, trailer: String, style: TrailerStyle) -> some View {
        VStack(spacing: 16) {
            // Section label
            Text(title)
                .font(.system(size: 11, weight: .semibold))
                .foregroundStyle(.white.opacity(0.3))
                .textCase(.uppercase)
                .tracking(2)

            // Decorative line
            Rectangle()
                .fill(.white.opacity(0.15))
                .frame(width: 30, height: 1)

            // Trailer text
            Text(trailer)
                .font(.system(size: style == .cinematic ? 16 : 17, design: .serif))
                .foregroundStyle(.white.opacity(0.85))
                .lineSpacing(style == .cinematic ? 10 : 8)
                .multilineTextAlignment(.center)
                .fixedSize(horizontal: false, vertical: true)
        }
        .padding(.horizontal, 32)
        .opacity(showContent ? 1 : 0)
        .offset(y: showContent ? 0 : 20)
        .animation(.easeOut(duration: 0.6).delay(style == .cinematic ? 0.2 : 0), value: showContent)
        .onAppear {
            withAnimation(.easeOut(duration: 0.6).delay(0.1)) {
                showContent = true
            }
        }
    }

    // MARK: - Error View

    private func errorView(_ error: String) -> some View {
        VStack(spacing: 24) {
            Image(systemName: "cloud.slash")
                .font(.system(size: 48))
                .foregroundStyle(.white.opacity(0.4))

            VStack(spacing: 8) {
                Text("Something went wrong")
                    .font(.system(size: 18, weight: .medium, design: .serif))
                    .foregroundStyle(.white)

                Text(error)
                    .font(.system(size: 14))
                    .foregroundStyle(.white.opacity(0.5))
                    .multilineTextAlignment(.center)
            }

            Button {
                errorMessage = nil
                generateTrailer()
            } label: {
                Text("Try Again")
                    .font(.system(size: 16, weight: .medium))
                    .foregroundStyle(.white)
                    .padding(.horizontal, 32)
                    .padding(.vertical, 14)
                    .background(.white.opacity(0.15))
                    .clipShape(Capsule())
            }
        }
        .padding(.horizontal, 40)
    }

    // MARK: - Actions

    private func checkCacheOrGenerate() {
        let chapterId = chapter.id.uuidString

        // Check professor cache
        let professorKey = TrailerCache.cacheKey(for: chapterId, style: .professor)
        let professorDescriptor = FetchDescriptor<TrailerCache>(
            predicate: #Predicate { $0.cacheKey == professorKey }
        )

        // Check cinematic cache
        let cinematicKey = TrailerCache.cacheKey(for: chapterId, style: .cinematic)
        let cinematicDescriptor = FetchDescriptor<TrailerCache>(
            predicate: #Predicate { $0.cacheKey == cinematicKey }
        )

        do {
            if let cached = try modelContext.fetch(professorDescriptor).first {
                professorTrailer = cached.trailerText
            }
            if let cached = try modelContext.fetch(cinematicDescriptor).first {
                cinematicTrailer = cached.trailerText
            }
        } catch {
            print("Failed to load cached trailers: \(error)")
        }

        // Generate trailer if not cached (based on book type)
        if currentTrailer == nil {
            generateTrailer()
        }
    }

    private func generateTrailer() {
        let content = getChapterContent()
        print("📚 [Trailer] Current book type: \(book.bookType.rawValue)")
        print("📚 [Trailer] Will show trailer style: \(trailerStyle == .professor ? "The Hook (fiction)" : "The Insight (non-fiction)")")

        // First detect book type if unknown
        if book.bookType == .unknown {
            print("📚 [Trailer] Book type unknown - starting detection...")
            isDetectingBookType = true
            Task {
                do {
                    let detectedType = try await apiService.detectBookType(
                        title: book.title,
                        author: book.author,
                        sampleContent: content
                    )
                    await MainActor.run {
                        book.bookType = detectedType
                        try? modelContext.save()
                        print("📚 [Trailer] Detection complete: \(detectedType.rawValue)")
                        print("📚 [Trailer] Now showing: \(detectedType == .fiction ? "The Hook" : "The Insight")")
                        isDetectingBookType = false
                        // Now generate the appropriate trailer
                        generateTrailerForCurrentStyle(content: content)
                    }
                } catch {
                    await MainActor.run {
                        print("📚 [Trailer] ⚠️ Detection failed: \(error), defaulting to fiction")
                        book.bookType = .fiction
                        try? modelContext.save()
                        isDetectingBookType = false
                        generateTrailerForCurrentStyle(content: content)
                    }
                }
            }
        } else {
            print("📚 [Trailer] Book type already known: \(book.bookType.rawValue)")
            generateTrailerForCurrentStyle(content: content)
        }
    }

    private func generateTrailerForCurrentStyle(content: String) {
        let style = trailerStyle

        if style == .professor && professorTrailer == nil {
            isGeneratingProfessor = true
            Task {
                do {
                    let trailer = try await apiService.generateTrailer(
                        chapterTitle: chapter.title,
                        chapterContent: content,
                        style: .professor,
                        language: book.language
                    )
                    await MainActor.run {
                        cacheTrailer(trailer, style: .professor)
                        professorTrailer = trailer
                        isGeneratingProfessor = false
                    }
                } catch {
                    await MainActor.run {
                        errorMessage = error.localizedDescription
                        isGeneratingProfessor = false
                    }
                }
            }
        } else if style == .cinematic && cinematicTrailer == nil {
            isGeneratingCinematic = true
            Task {
                do {
                    let trailer = try await apiService.generateTrailer(
                        chapterTitle: chapter.title,
                        chapterContent: content,
                        style: .cinematic,
                        language: book.language
                    )
                    await MainActor.run {
                        cacheTrailer(trailer, style: .cinematic)
                        cinematicTrailer = trailer
                        isGeneratingCinematic = false
                    }
                } catch {
                    await MainActor.run {
                        errorMessage = error.localizedDescription
                        isGeneratingCinematic = false
                    }
                }
            }
        }
    }

    private func getChapterContent() -> String {
        guard let href = chapter.spineItems.first else { return "" }

        let components = href.components(separatedBy: "#")
        let file = components.first ?? href
        let anchor = components.count > 1 ? components[1] : nil
        let fileURL = book.contentRootURL.appendingPathComponent(file)

        guard let html = try? String(contentsOf: fileURL, encoding: .utf8) else {
            return ""
        }

        // Determine end boundary from spineItems[1] if it's in the same file
        var endAnchor: String? = nil
        if chapter.spineItems.count > 1 {
            let nextComponents = chapter.spineItems[1].components(separatedBy: "#")
            let nextFile = nextComponents.first ?? chapter.spineItems[1]
            if nextFile == file || nextFile.isEmpty {
                endAnchor = nextComponents.count > 1 ? nextComponents[1] : nil
            }
        }

        // Extract content between anchors
        var content = html
        if let startAnchor = anchor {
            content = extractFromAnchor(startAnchor, html: html, endAnchor: endAnchor)
        } else if let endAnchor = endAnchor {
            content = extractToAnchor(endAnchor, html: html)
        }

        return stripHTML(content)
    }

    private func extractFromAnchor(_ id: String, html: String, endAnchor: String? = nil) -> String {
        let patterns = ["id=\"\(id)\"", "id='\(id)'"]
        var startIdx: String.Index?

        for pattern in patterns {
            if let range = html.range(of: pattern, options: .caseInsensitive) {
                var idx = range.lowerBound
                while idx > html.startIndex {
                    idx = html.index(before: idx)
                    if html[idx] == "<" {
                        startIdx = idx
                        break
                    }
                }
                if startIdx != nil { break }
            }
        }

        guard let start = startIdx else { return html }

        var endIdx = html.endIndex
        if let endAnchor = endAnchor {
            let endPatterns = ["id=\"\(endAnchor)\"", "id='\(endAnchor)'"]
            for pattern in endPatterns {
                if let range = html.range(of: pattern, options: .caseInsensitive, range: start..<html.endIndex) {
                    var idx = range.lowerBound
                    while idx > start {
                        idx = html.index(before: idx)
                        if html[idx] == "<" {
                            endIdx = idx
                            break
                        }
                    }
                    break
                }
            }
        }

        return String(html[start..<endIdx])
    }

    private func extractToAnchor(_ endAnchor: String, html: String) -> String {
        let patterns = ["id=\"\(endAnchor)\"", "id='\(endAnchor)'"]
        for pattern in patterns {
            if let range = html.range(of: pattern, options: .caseInsensitive) {
                var idx = range.lowerBound
                while idx > html.startIndex {
                    idx = html.index(before: idx)
                    if html[idx] == "<" {
                        return String(html[..<idx])
                    }
                }
            }
        }
        return html
    }

    private func stripHTML(_ html: String) -> String {
        var text = html
        text = text.replacingOccurrences(
            of: "<script[^>]*>.*?</script>",
            with: "",
            options: [.regularExpression, .caseInsensitive]
        )
        text = text.replacingOccurrences(
            of: "<style[^>]*>.*?</style>",
            with: "",
            options: [.regularExpression, .caseInsensitive]
        )
        text = text.replacingOccurrences(
            of: "<[^>]+>",
            with: " ",
            options: .regularExpression
        )
        text = text.replacingOccurrences(of: "&nbsp;", with: " ")
        text = text.replacingOccurrences(of: "&amp;", with: "&")
        text = text.replacingOccurrences(of: "&lt;", with: "<")
        text = text.replacingOccurrences(of: "&gt;", with: ">")
        text = text.replacingOccurrences(of: "&quot;", with: "\"")
        text = text.replacingOccurrences(of: "&#39;", with: "'")
        text = text.replacingOccurrences(of: "&apos;", with: "'")
        text = text.replacingOccurrences(
            of: "\\s+",
            with: " ",
            options: .regularExpression
        )
        return text.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    private func cacheTrailer(_ trailer: String, style: TrailerStyle) {
        let chapterId = chapter.id.uuidString
        let key = TrailerCache.cacheKey(for: chapterId, style: style)

        let descriptor = FetchDescriptor<TrailerCache>(
            predicate: #Predicate { $0.cacheKey == key }
        )

        do {
            if let existing = try modelContext.fetch(descriptor).first {
                existing.trailerText = trailer
                existing.generatedAt = Date()
            } else {
                let cache = TrailerCache(chapterId: chapterId, style: style, trailerText: trailer)
                modelContext.insert(cache)
            }
            try modelContext.save()
        } catch {
            print("Failed to cache trailer: \(error)")
        }
    }
}

// MARK: - Animated Orb

struct AnimatedOrb: View {
    @State private var animate = false

    var body: some View {
        ZStack {
            ForEach(0..<3) { i in
                Circle()
                    .stroke(
                        LinearGradient(
                            colors: [
                                Color.purple.opacity(0.3),
                                Color.blue.opacity(0.1)
                            ],
                            startPoint: .topLeading,
                            endPoint: .bottomTrailing
                        ),
                        lineWidth: 1
                    )
                    .scaleEffect(animate ? 1.0 + Double(i) * 0.3 : 0.8 + Double(i) * 0.3)
                    .opacity(animate ? 0 : 0.6)
                    .animation(
                        .easeOut(duration: 2.0)
                        .repeatForever(autoreverses: false)
                        .delay(Double(i) * 0.4),
                        value: animate
                    )
            }

            Circle()
                .fill(
                    RadialGradient(
                        colors: [
                            Color.purple.opacity(0.6),
                            Color.blue.opacity(0.4),
                            Color.purple.opacity(0.2)
                        ],
                        center: .center,
                        startRadius: 0,
                        endRadius: 50
                    )
                )
                .frame(width: 60, height: 60)
                .blur(radius: 2)
                .scaleEffect(animate ? 1.1 : 0.9)
                .animation(
                    .easeInOut(duration: 1.5)
                    .repeatForever(autoreverses: true),
                    value: animate
                )

            Circle()
                .fill(.white.opacity(0.8))
                .frame(width: 8, height: 8)
                .blur(radius: 2)
                .scaleEffect(animate ? 1.2 : 0.8)
                .animation(
                    .easeInOut(duration: 1.0)
                    .repeatForever(autoreverses: true),
                    value: animate
                )
        }
        .onAppear {
            animate = true
        }
    }
}

// MARK: - Preview

#Preview {
    ChapterTrailerSheet(
        chapter: Chapter(title: "The Beginning", order: 0, spineItems: []),
        book: Book(title: "Sample Book", author: "Author", bookFolderName: "preview-book")
    )
    .modelContainer(for: [Book.self, Chapter.self, TrailerCache.self], inMemory: true)
}
