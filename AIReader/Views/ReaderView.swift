//
//  ReaderView.swift
//  AIReader
//
//  Main reading interface for EPUB content.
//

import SwiftUI
import SwiftData
import WebKit

// MARK: - Summary Mode

enum SummaryMode: String, CaseIterable {
    case chapterOverview = "Chapter Overview"
    case sectionSummaries = "Section Summaries"
    case titlesOnly = "Titles Only"
}

// MARK: - Reader View

struct ReaderView: View {
    let book: Book
    let startChapter: Chapter

    @Environment(\.modelContext) private var modelContext

    @State private var currentChapterIndex: Int = 0
    @State private var webViewStore = WebViewStore()
    @State private var showTrailerSheet = false
    @State private var trailerIconActive = false
    @State private var trailerIconPulse = false

    // Chapter Map state (persisted to UserDefaults)
    @AppStorage("mapModeEnabled") private var mapModeEnabled = false
    @State private var currentSections: [ChapterSection] = []
    @State private var currentReadSections: Set<Int> = []
    @State private var isLoadingMap = false
    @State private var currentMapCache: ChapterMapCache?

    // Summary mode selection
    @State private var showSummaryModeSheet = false
    @State private var chapterOverviewSummary: String? = nil
    @State private var currentSummaryMode: SummaryMode? = nil

    // Progressive loading state
    @State private var allBlocks: [String] = []
    @State private var analyzedUpToIndex: Int = 0
    @State private var isLoadingMoreSections = false
    @State private var totalBlockCount: Int = 0
    private let blocksPerBatch = 25  // Analyze 25 blocks at a time

    private let apiService = ClaudeAPIService.shared
    private var visibleChapters: [Chapter] { book.visibleChapters }

    private var currentChapter: Chapter? {
        guard currentChapterIndex >= 0, currentChapterIndex < visibleChapters.count else { return nil }
        return visibleChapters[currentChapterIndex]
    }

    var body: some View {
        ZStack {
            EPUBWebView(webViewStore: webViewStore)

            // Loading overlay for Chapter Overview
            if isLoadingMap && currentSummaryMode == .chapterOverview {
                overviewLoadingOverlay
            }
        }
        .safeAreaInset(edge: .bottom) {
            bottomToolbar
        }
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .principal) {
                VStack(spacing: 2) {
                    Text(currentChapter?.title ?? "Reader")
                        .font(.headline)
                        .lineLimit(1)

                    Text("\(currentChapterIndex + 1) / \(visibleChapters.count)")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
            }
        }
        .fullScreenCover(isPresented: $showTrailerSheet) {
            if let chapter = currentChapter {
                ChapterTrailerSheet(chapter: chapter, book: book)
            }
        }
        .sheet(isPresented: $showSummaryModeSheet) {
            SummaryModeSheet(
                isPresented: $showSummaryModeSheet,
                onSelectMode: { mode in
                    handleSummaryModeSelected(mode)
                }
            )
            .presentationDetents([.height(200)])
        }
        .onAppear {
            print("📖 ReaderView appeared")
            setupInitialChapter()
        }
        .onChange(of: currentChapterIndex) { _, _ in
            // Reset trailer icon state when chapter changes
            trailerIconActive = false
            trailerIconPulse = false
            // Reset section data when chapter changes (but keep mapModeEnabled preference)
            currentSections = []
            currentReadSections = []
            currentMapCache = nil
            // Reset progressive loading state
            allBlocks = []
            analyzedUpToIndex = 0
            totalBlockCount = 0
            // Reset chapter overview for new chapter
            chapterOverviewSummary = nil
            // Load chapter based on current mode
            if mapModeEnabled {
                if currentSummaryMode == .chapterOverview {
                    loadChapterOverview()
                } else {
                    loadChapterWithMap()
                }
            } else {
                loadCurrentChapter()
            }
        }
        .onChange(of: mapModeEnabled) { _, newValue in
            if newValue {
                // Guard against loading if already loading (prevents duplicate calls)
                guard !isLoadingMap else {
                    print("📖 onChange(mapModeEnabled): Already loading map, skipping")
                    return
                }
                // Only load section summaries if that's the mode (not chapter overview)
                if currentSummaryMode != .chapterOverview {
                    loadChapterWithMap()
                }
            } else {
                // Clear callbacks when map mode is disabled
                webViewStore.onSectionReadToggle = nil
                webViewStore.onNeedMoreSections = nil
                loadCurrentChapter()
            }
        }
        .onChange(of: currentSummaryMode) { oldValue, newValue in
            // Handle switching between sectionSummaries and titlesOnly (same data, different display)
            let sectionModes: Set<SummaryMode?> = [.sectionSummaries, .titlesOnly]
            if sectionModes.contains(oldValue) && sectionModes.contains(newValue) && mapModeEnabled {
                // Just reload with different display, no refetch needed
                print("📖 Switching between section modes: \(oldValue?.rawValue ?? "nil") -> \(newValue?.rawValue ?? "nil")")
                reloadWithSections()
            }
        }
    }

    private func handleMapToggle() {
        if mapModeEnabled {
            // Turn off map mode
            mapModeEnabled = false
            currentSummaryMode = nil
            chapterOverviewSummary = nil
        } else {
            // Show mode selection sheet
            showSummaryModeSheet = true
        }
    }

    private func handleSummaryModeSelected(_ mode: SummaryMode) {
        currentSummaryMode = mode
        switch mode {
        case .chapterOverview:
            loadChapterOverview()
        case .sectionSummaries:
            mapModeEnabled = true
        case .titlesOnly:
            mapModeEnabled = true
        }
    }

    private func loadChapterOverview() {
        guard let chapter = currentChapter else { return }

        let chapterId = chapter.id.uuidString

        // Check cache first
        let descriptor = FetchDescriptor<ChapterMapCache>(
            predicate: #Predicate { $0.chapterId == chapterId }
        )

        do {
            if let cached = try modelContext.fetch(descriptor).first,
               let cachedOverview = cached.overviewSummary {
                print("📖 Using cached chapter overview for: \(chapter.title)")
                chapterOverviewSummary = cachedOverview
                mapModeEnabled = true
                reloadWithChapterOverview()
                return
            }
        } catch {
            print("🔴 Failed to check overview cache: \(error)")
        }

        // No cache, generate new overview
        isLoadingMap = true
        mapModeEnabled = true

        Task {
            do {
                let html = getChapterHTML()
                let plainText = extractPlainText(from: html)

                print("📖 Generating chapter overview for: \(chapter.title)")
                print("📖 Plain text length: \(plainText.count)")

                let summary = try await apiService.generateChapterOverview(
                    chapterTitle: chapter.title,
                    chapterContent: plainText,
                    language: book.language
                )

                await MainActor.run {
                    chapterOverviewSummary = summary
                    isLoadingMap = false

                    // Save to cache
                    saveOverviewToCache(chapterId: chapterId, overview: summary)

                    reloadWithChapterOverview()
                }
            } catch {
                print("🔴 Failed to generate chapter overview: \(error)")
                await MainActor.run {
                    isLoadingMap = false
                    mapModeEnabled = false
                }
            }
        }
    }

    private func saveOverviewToCache(chapterId: String, overview: String) {
        let descriptor = FetchDescriptor<ChapterMapCache>(
            predicate: #Predicate { $0.chapterId == chapterId }
        )

        do {
            if let existing = try modelContext.fetch(descriptor).first {
                existing.overviewSummary = overview
            } else {
                let cache = ChapterMapCache(chapterId: chapterId, sections: [])
                cache.overviewSummary = overview
                modelContext.insert(cache)
            }
            try modelContext.save()
            print("💾 Saved overview to cache")
        } catch {
            print("🔴 Failed to save overview to cache: \(error)")
        }
    }

    private func extractPlainText(from html: String) -> String {
        var text = html
        // Remove script and style tags
        text = text.replacingOccurrences(of: "<script[^>]*>.*?</script>", with: "", options: [.regularExpression, .caseInsensitive])
        text = text.replacingOccurrences(of: "<style[^>]*>.*?</style>", with: "", options: [.regularExpression, .caseInsensitive])
        // Remove HTML tags
        text = text.replacingOccurrences(of: "<[^>]+>", with: " ", options: .regularExpression)
        // Decode entities
        text = text.replacingOccurrences(of: "&nbsp;", with: " ")
        text = text.replacingOccurrences(of: "&amp;", with: "&")
        text = text.replacingOccurrences(of: "&lt;", with: "<")
        text = text.replacingOccurrences(of: "&gt;", with: ">")
        text = text.replacingOccurrences(of: "&quot;", with: "\"")
        // Normalize whitespace
        text = text.replacingOccurrences(of: "\\s+", with: " ", options: .regularExpression)
        return text.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    private func loadChapterWithMap() {
        guard let chapter = currentChapter else {
            print("🔴 loadChapterWithMap: No current chapter")
            return
        }

        print("🟢 loadChapterWithMap: Starting for chapter '\(chapter.title)'")

        // Set up callbacks
        webViewStore.onSectionReadToggle = { [self] blockIndex, isRead in
            handleSectionReadToggle(blockIndex: blockIndex, isRead: isRead)
        }
        webViewStore.onNeedMoreSections = { [self] in
            print("🟡 onNeedMoreSections callback triggered")
            loadMoreSections()
        }

        // Check cache first
        let chapterId = chapter.id.uuidString
        let descriptor = FetchDescriptor<ChapterMapCache>(
            predicate: #Predicate { $0.chapterId == chapterId }
        )

        do {
            if let cached = try modelContext.fetch(descriptor).first {
                print("🟢 Found cached map: \(cached.sections.count) sections, analyzedUpTo=\(cached.analyzedUpToIndex)")

                // Extract blocks first to know total count
                let html = getChapterHTML()
                allBlocks = webViewStore.extractBlocks(from: html)
                totalBlockCount = allBlocks.count
                print("🟢 Total blocks in chapter: \(totalBlockCount)")

                // If cache is empty/useless (0 sections, 0 analyzed), delete it and start fresh
                if cached.sections.isEmpty && cached.analyzedUpToIndex == 0 {
                    print("🟡 Cache is empty, deleting and starting fresh analysis")
                    modelContext.delete(cached)
                    try? modelContext.save()
                    // Fall through to fresh analysis below
                } else {
                    // Use valid cached data
                    currentSections = cached.sections
                    currentReadSections = cached.readSections
                    analyzedUpToIndex = cached.analyzedUpToIndex
                    currentMapCache = cached

                    reloadWithSections()

                    // If not fully analyzed, ACTUALLY resume the analysis
                    if analyzedUpToIndex < totalBlockCount {
                        print("📍 Resuming analysis from block \(analyzedUpToIndex) of \(totalBlockCount)")
                        isLoadingMap = true
                        Task {
                            print("🟢 Starting analyzeNextBatch task (resume)")
                            await analyzeNextBatch(chapterId: chapterId, isInitial: true)
                        }
                    }
                    return
                }
            } else {
                print("🟡 No cached map found, starting fresh analysis")
            }
        } catch {
            print("🔴 Failed to load cached map: \(error)")
        }

        // Extract blocks first
        let html = getChapterHTML()
        print("🟢 Got chapter HTML, length: \(html.count)")
        allBlocks = webViewStore.extractBlocks(from: html)
        totalBlockCount = allBlocks.count
        print("🟢 Extracted \(totalBlockCount) blocks from HTML")

        guard !allBlocks.isEmpty else {
            print("🔴 Failed to extract blocks from chapter")
            isLoadingMap = false
            mapModeEnabled = false
            return
        }

        print("📊 Progressive loading: \(totalBlockCount) total blocks, analyzing first \(blocksPerBatch)")

        // Start progressive analysis
        isLoadingMap = true
        analyzedUpToIndex = 0
        currentSections = []

        // Show the chapter immediately with progress bar in "Analyzing" state
        // This gives the user visual feedback that analysis has started
        reloadWithSections()

        Task {
            print("🟢 Starting analyzeNextBatch task (initial=true)")
            await analyzeNextBatch(chapterId: chapterId, isInitial: true)
        }
    }

    /// Analyzes the next batch of blocks with retry support
    private func analyzeNextBatch(chapterId: String, isInitial: Bool, retryCount: Int = 0) async {
        let startIndex = analyzedUpToIndex
        let endIndex = min(startIndex + blocksPerBatch, totalBlockCount)

        print("🟢 analyzeNextBatch: startIndex=\(startIndex), endIndex=\(endIndex), totalBlockCount=\(totalBlockCount), isInitial=\(isInitial), retry=\(retryCount)")

        guard startIndex < totalBlockCount else {
            print("✅ Chapter fully analyzed (startIndex >= totalBlockCount)")
            await MainActor.run {
                isLoadingMap = false
                isLoadingMoreSections = false
            }
            return
        }

        print("📡 Calling API to analyze blocks \(startIndex + 1) to \(endIndex)...")
        print("🌍 Book language: \(book.language ?? "nil") (source: \(book.languageSource ?? "unknown"))")
        print("📚 Book type: \(book.bookType)")

        do {
            let newSections = try await apiService.analyzeChapterMapRange(
                blocks: allBlocks,
                startIndex: startIndex,
                endIndex: endIndex,
                language: book.language,
                bookType: book.bookType
            )

            await MainActor.run {
                print("✅ API returned \(newSections.count) sections for blocks \(startIndex + 1)-\(endIndex)")
                for section in newSections {
                    let hasSummary = section.summary != nil && !section.summary!.isEmpty
                    print("   - Section at block \(section.blockIndex): \(section.title) (\(section.type)) - summary: \(hasSummary ? "YES (\(section.summary!.prefix(50))...)" : "NO")")
                }

                // Merge new sections
                currentSections.append(contentsOf: newSections)
                analyzedUpToIndex = endIndex
                print("🟢 Updated: currentSections.count=\(currentSections.count), analyzedUpToIndex=\(analyzedUpToIndex)")

                // Update or create cache
                if let cache = currentMapCache {
                    cache.sections = currentSections
                    cache.analyzedUpToIndex = analyzedUpToIndex
                    try? modelContext.save()
                    print("🟢 Updated existing cache")
                } else {
                    let cache = ChapterMapCache(chapterId: chapterId, sections: currentSections)
                    cache.analyzedUpToIndex = analyzedUpToIndex
                    modelContext.insert(cache)
                    try? modelContext.save()
                    currentMapCache = cache
                    print("🟢 Created new cache")
                }

                if isInitial {
                    print("🟢 Initial load complete, calling reloadWithSections()")
                    isLoadingMap = false
                    reloadWithSections()
                } else {
                    print("🟢 Subsequent load complete, reloading page with all sections")
                    isLoadingMoreSections = false
                    // Save scroll position, reload, then restore
                    webViewStore.saveAndReloadWithSections {
                        self.reloadWithSections()
                    }
                }
            }
        } catch {
            // Retry once on timeout
            let isTimeout = (error as NSError).code == -1001
            if isTimeout && retryCount < 1 {
                print("🟡 Timeout on batch analysis, retrying... (attempt \(retryCount + 1))")
                await analyzeNextBatch(chapterId: chapterId, isInitial: isInitial, retryCount: retryCount + 1)
                return
            }

            await MainActor.run {
                print("🔴 Failed to analyze batch: \(error)")
                isLoadingMap = false
                isLoadingMoreSections = false
            }
        }
    }

    /// Called when user scrolls near the end of analyzed content
    private func loadMoreSections() {
        print("🟡 loadMoreSections called: isLoadingMoreSections=\(isLoadingMoreSections), isLoadingMap=\(isLoadingMap), analyzedUpToIndex=\(analyzedUpToIndex), totalBlockCount=\(totalBlockCount)")

        guard !isLoadingMoreSections else {
            print("🟡 loadMoreSections: Already loading, skipping")
            return
        }
        guard !isLoadingMap else {
            print("🟡 loadMoreSections: Initial load in progress, skipping")
            return
        }
        guard analyzedUpToIndex < totalBlockCount else {
            print("🟡 loadMoreSections: Already fully analyzed, skipping")
            return
        }
        guard let chapterId = currentChapter?.id.uuidString else {
            print("🔴 loadMoreSections: No current chapter")
            return
        }

        print("📜 User scrolled near end, loading more sections...")
        isLoadingMoreSections = true

        Task {
            await analyzeNextBatch(chapterId: chapterId, isInitial: false)
        }
    }

    /// Injects new section markers into the existing WebView
    private func injectNewSections(_ newSections: [ChapterSection]) {
        webViewStore.injectSections(
            newSections,
            readSections: currentReadSections,
            totalSectionCount: currentSections.count
        )
    }

    private func handleSectionReadToggle(blockIndex: Int, isRead: Bool) {
        if isRead {
            currentReadSections.insert(blockIndex)
        } else {
            currentReadSections.remove(blockIndex)
        }

        // Persist to cache
        if let cache = currentMapCache {
            cache.readSections = currentReadSections
            try? modelContext.save()
            print("💾 Saved read state: \(currentReadSections.count) sections read")
        }
    }

    private func reloadWithSections() {
        guard let chapter = currentChapter else {
            print("🔴 reloadWithSections: No current chapter")
            return
        }

        print("🟢 reloadWithSections: sections=\(currentSections.count), analyzedUpTo=\(analyzedUpToIndex), totalBlocks=\(totalBlockCount)")

        let contentRootURL = book.contentRootURL
        let bookRootURL = book.baseURL
        let titlesOnly = currentSummaryMode == .titlesOnly

        webViewStore.loadChapter(
            chapter,
            contentRootURL: contentRootURL,
            bookRootURL: bookRootURL,
            sections: currentSections,
            readSections: currentReadSections,
            analyzedUpToIndex: analyzedUpToIndex,
            totalBlocks: totalBlockCount,
            titlesOnly: titlesOnly
        )
    }

    private func reloadWithChapterOverview() {
        guard let chapter = currentChapter,
              let summary = chapterOverviewSummary else {
            print("🔴 reloadWithChapterOverview: No chapter or summary")
            return
        }

        print("🟢 reloadWithChapterOverview: summary length=\(summary.count)")

        let contentRootURL = book.contentRootURL
        let bookRootURL = book.baseURL

        webViewStore.loadChapterWithOverview(
            chapter,
            contentRootURL: contentRootURL,
            bookRootURL: bookRootURL,
            overviewSummary: summary
        )
    }

    private func getChapterHTML() -> String {
        guard let chapter = currentChapter,
              let href = chapter.spineItems.first else { return "" }

        let components = href.components(separatedBy: "#")
        let file = components.first ?? href
        let anchor = components.count > 1 ? components[1] : nil
        let fileURL = book.contentRootURL.appendingPathComponent(file)

        guard let html = try? String(contentsOf: fileURL, encoding: .utf8) else { return "" }

        // Determine end boundary from spineItems[1] if it's in the same file
        var endAnchor: String? = nil
        if chapter.spineItems.count > 1 {
            let (nextFile, nextAnchorVal) = webViewStore.parseHref(chapter.spineItems[1])
            if nextFile == file || nextFile.isEmpty {
                endAnchor = nextAnchorVal
            }
        }

        // Extract content between anchors
        if let startAnchor = anchor {
            return webViewStore.extractFromAnchor(startAnchor, html: html, endAnchor: endAnchor)
        } else if let endAnchor = endAnchor {
            // Extract from start to end anchor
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
        }

        return html
    }

    private func handleTrailerTap() {
        if trailerIconActive {
            // Second tap - open sheet
            showTrailerSheet = true
            trailerIconActive = false
            trailerIconPulse = false
        } else {
            // First tap - activate with pulse
            trailerIconActive = true
            trailerIconPulse = true

            // Auto-deactivate after 3 seconds if not tapped again
            DispatchQueue.main.asyncAfter(deadline: .now() + 3) {
                if trailerIconActive && !showTrailerSheet {
                    withAnimation(.easeOut(duration: 0.3)) {
                        trailerIconActive = false
                        trailerIconPulse = false
                    }
                }
            }
        }
    }

    // MARK: - Bottom Toolbar

    private var bottomToolbar: some View {
        HStack {
            // Left arrow - Previous chapter
            Button {
                currentChapterIndex -= 1
                loadCurrentChapter()
            } label: {
                Image(systemName: "chevron.left")
                    .font(.system(size: 20, weight: .medium))
                    .foregroundStyle(currentChapterIndex <= 0 ? .tertiary : .primary)
                    .frame(width: 44, height: 44)
            }
            .disabled(currentChapterIndex <= 0)

            Spacer()

            // Center action buttons
            HStack(spacing: 24) {
                // Create Trailer button
                BottomToolbarButton(
                    icon: "sparkles",
                    isActive: trailerIconActive,
                    isLoading: false
                ) {
                    handleTrailerTap()
                }

                // Split in Chunks button (Section Summaries)
                BottomToolbarButton(
                    icon: "list.bullet.rectangle",
                    isActive: mapModeEnabled && currentSummaryMode == .sectionSummaries,
                    isLoading: isLoadingMap && currentSummaryMode == .sectionSummaries
                ) {
                    if mapModeEnabled && currentSummaryMode == .sectionSummaries {
                        mapModeEnabled = false
                        currentSummaryMode = nil
                    } else {
                        currentSummaryMode = .sectionSummaries
                        mapModeEnabled = true
                    }
                }

                // Chapter Overview button
                BottomToolbarButton(
                    icon: "doc.text",
                    isActive: mapModeEnabled && currentSummaryMode == .chapterOverview,
                    isLoading: isLoadingMap && currentSummaryMode == .chapterOverview
                ) {
                    if mapModeEnabled && currentSummaryMode == .chapterOverview {
                        mapModeEnabled = false
                        currentSummaryMode = nil
                        chapterOverviewSummary = nil
                    } else {
                        currentSummaryMode = .chapterOverview
                        loadChapterOverview()
                    }
                }

                // Titles Only button
                BottomToolbarButton(
                    icon: "list.dash",
                    isActive: mapModeEnabled && currentSummaryMode == .titlesOnly,
                    isLoading: isLoadingMap && currentSummaryMode == .titlesOnly
                ) {
                    if mapModeEnabled && currentSummaryMode == .titlesOnly {
                        mapModeEnabled = false
                        currentSummaryMode = nil
                    } else {
                        currentSummaryMode = .titlesOnly
                        mapModeEnabled = true
                    }
                }
            }

            Spacer()

            // Right arrow - Next chapter
            Button {
                currentChapterIndex += 1
                loadCurrentChapter()
            } label: {
                Image(systemName: "chevron.right")
                    .font(.system(size: 20, weight: .medium))
                    .foregroundStyle(currentChapterIndex >= visibleChapters.count - 1 ? .tertiary : .primary)
                    .frame(width: 44, height: 44)
            }
            .disabled(currentChapterIndex >= visibleChapters.count - 1)
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 12)
        .background(.ultraThinMaterial)
    }

    private var overviewLoadingOverlay: some View {
        ZStack {
            Color(.systemBackground)
                .opacity(0.95)
                .ignoresSafeArea()

            VStack(spacing: 20) {
                ProgressView()
                    .scaleEffect(1.2)
                    .tint(.green)

                Text("Creating overview...")
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
            }
        }
        .transition(.opacity)
        .animation(.easeInOut(duration: 0.2), value: isLoadingMap)
    }

    private func setupInitialChapter() {
        if let index = visibleChapters.firstIndex(where: { $0.id == startChapter.id }) {
            currentChapterIndex = index
        }
        // Load chapter with or without map based on saved preference
        // Guard against loading if already loading (prevents duplicate calls)
        guard !isLoadingMap else {
            print("📖 setupInitialChapter: Already loading map, skipping")
            return
        }
        if mapModeEnabled {
            loadChapterWithMap()
        } else {
            loadCurrentChapter()
        }
    }

    private func loadCurrentChapter() {
        guard let chapter = currentChapter else {
            print("❌ No current chapter")
            return
        }

        print("\n==============================")
        print("📘 Loading chapter:", chapter.title)
        print("📘 Spine items:", chapter.spineItems)
        print("🌍 Book language: \(book.language ?? "nil") (source: \(book.languageSource ?? "unknown"))")
        print("📚 Visible chapters:", visibleChapters.map { "\($0.order):\($0.title)" })

        // ✅ HREFs resolve relative to OPF directory
        let contentRootURL = book.contentRootURL
        print("📂 Content root:", contentRootURL.path)

        // ✅ Read access should include the whole unzipped book root
        let bookRootURL = book.baseURL

        webViewStore.loadChapter(
            chapter,
            contentRootURL: contentRootURL,
            bookRootURL: bookRootURL
        )
    }
}
