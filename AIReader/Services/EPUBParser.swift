import Foundation
import ZIPFoundation
import SwiftSoup
import NaturalLanguage

// MARK: - Parsed EPUB Structure

struct ParsedEPUB {
    let title: String
    let author: String
    let coverImagePath: String?
    let chapters: [ParsedChapter]
    let bookFolderName: String  // Just the folder name (e.g. "ABC123-UUID")
    let basePath: URL           // Full path for internal use during parsing
    let contentRootPath: String // OPF directory relative to basePath (e.g. "OEBPS", "OPS", or "")
    let language: String?       // BCP-47 code: "en", "es", "it", etc.
    let languageSource: String  // "metadata" or "detected"
}

struct ParsedChapter {
    let id: String
    let title: String
    let spineItems: [String] // [currentHref, nextHref(optional)]
    let order: Int
}

// MARK: - EPUB Parser

final class EPUBParser {
    
    enum ParserError: Error, LocalizedError {
        case invalidEPUB(String)
        case containerNotFound
        case opfNotFound
        case parsingFailed(String)
        
        var errorDescription: String? {
            switch self {
            case .invalidEPUB(let msg): return "Invalid EPUB: \(msg)"
            case .containerNotFound: return "container.xml not found"
            case .opfNotFound: return "OPF file not found"
            case .parsingFailed(let msg): return "Parsing failed: \(msg)"
            }
        }
    }
    
    private let fileManager = FileManager.default
    
    // MARK: - XML Preprocessing
    
    private func cleanXMLForParsing(_ content: String) -> String {
        var cleaned = content
        if let range = cleaned.range(of: #"<\?xml[^?]*\?>"#, options: .regularExpression) {
            cleaned.removeSubrange(range)
        }
        cleaned = cleaned.trimmingCharacters(in: .whitespacesAndNewlines)
        return cleaned
    }
    
    // MARK: - Main Parse Method
    
    func parse(epubURL: URL) async throws -> ParsedEPUB {
        let documentsURL = fileManager.urls(for: .documentDirectory, in: .userDomainMask)[0]
        let bookID = UUID().uuidString
        let destinationURL = documentsURL.appendingPathComponent("Books/\(bookID)")
        
        do {
            try fileManager.createDirectory(at: destinationURL, withIntermediateDirectories: true)
        } catch {
            throw ParserError.parsingFailed("Failed to create directory: \(error.localizedDescription)")
        }
        
        do {
            try fileManager.unzipItem(at: epubURL, to: destinationURL)
        } catch {
            throw ParserError.parsingFailed("Failed to unzip EPUB: \(error.localizedDescription)")
        }
        
        // Find OPF path via META-INF/container.xml
        let opfPath: String
        do {
            opfPath = try findOPFPath(in: destinationURL)
        } catch {
            throw ParserError.parsingFailed("Failed to parse container.xml: \(error.localizedDescription)")
        }
        
        let opfURL = destinationURL.appendingPathComponent(opfPath)
        let opfDirectory = opfURL.deletingLastPathComponent()
        
        // ✅ contentRootPath: relative path from unzip root to OPF directory
        let contentRootPath = opfDirectory.path
            .replacingOccurrences(of: destinationURL.path, with: "")
            .trimmingCharacters(in: CharacterSet(charactersIn: "/"))
        
        // Parse OPF
        let opfData: OPFData
        do {
            let opfContent = try readFileContent(at: opfURL)
            opfData = try parseOPF(opfContent)
        } catch {
            throw ParserError.parsingFailed("Failed to parse OPF: \(error.localizedDescription)")
        }
        
        // ✅ Debug to confirm OPF is good
        print("🧷 Spine count:", opfData.spine.count)
        print("📦 Manifest count:", opfData.manifest.count)
        
        // Parse TOC (EPUB3 nav or EPUB2 ncx)
        let tocEntriesRaw: [TOCEntry]
        do {
            tocEntriesRaw = try parseTOC(opfData: opfData, opfDirectory: opfDirectory)
        } catch {
            throw ParserError.parsingFailed("Failed to parse TOC: \(error.localizedDescription)")
        }
        
        // Normalize TOC hrefs to OPF root (very important)
        let tocEntries = tocEntriesRaw.map {
            TOCEntry(
                title: $0.title,
                contentPath: normalizeHrefToOPFRoot($0.contentPath, opfDirectory: opfDirectory),
                order: $0.order
            )
        }
        
        print("📑 TOC count:", tocEntries.count)
        
        // ✅ THE FIX: if TOC is empty OR useless (only "Start"), fallback to spine
        let parsedChapters: [ParsedChapter]
        if tocEntries.count <= 1 {
            print("⚠️ TOC has \(tocEntries.count) entries — using SPINE fallback")
            parsedChapters = buildChaptersFromSpine(opfData: opfData)
        } else {
            print("✅ TOC has \(tocEntries.count) entries — using TOC")
            parsedChapters = buildChaptersFromTOC(tocEntries: tocEntries)
        }
        
        print("📚 Built chapters count:", parsedChapters.count)
        if let first = parsedChapters.first {
            print("📚 First chapter:", first.title, "href:", first.spineItems.first ?? "nil")
        }
        
        // Cover
        let coverPath = resolveCoverPath(opfData: opfData, opfDirectory: opfDirectory, baseURL: destinationURL)

        // Language detection: prefer metadata, fallback to text detection
        var language = opfData.language
        var languageSource = "metadata"

        if language == nil {
            // Fallback: detect language from first chapter content
            language = detectLanguageFromContent(chapters: parsedChapters, opfDirectory: opfDirectory)
            languageSource = language != nil ? "detected" : "unknown"
        }

        if let lang = language {
            print("📖 Book language: \(lang) (source: \(languageSource))")
        } else {
            print("📖 Book language: unknown, defaulting to English")
        }

        return ParsedEPUB(
            title: opfData.title,
            author: opfData.author,
            coverImagePath: coverPath,
            chapters: parsedChapters,
            bookFolderName: bookID,  // Just the folder name (UUID)
            basePath: destinationURL,
            contentRootPath: contentRootPath,
            language: language,
            languageSource: languageSource
        )
    }
    
    // MARK: - File Reading Helper
    
    private func readFileContent(at url: URL) throws -> String {
        if let content = try? String(contentsOf: url, encoding: .utf8) { return content }
        if let content = try? String(contentsOf: url, encoding: .isoLatin1) { return content }
        if let content = try? String(contentsOf: url, encoding: .ascii) { return content }
        let data = try Data(contentsOf: url)
        if let content = String(data: data, encoding: .utf8) { return content }
        throw ParserError.parsingFailed("Cannot read file: \(url.lastPathComponent)")
    }
    
    // MARK: - Container.xml Parsing
    
    private func findOPFPath(in directory: URL) throws -> String {
        let containerURL = directory.appendingPathComponent("META-INF/container.xml")
        guard fileManager.fileExists(atPath: containerURL.path) else {
            throw ParserError.containerNotFound
        }
        
        let data = try Data(contentsOf: containerURL)
        let parser = SimpleXMLParser()
        let root = try parser.parse(data: data)
        
        guard let rootfile = root.findFirst("rootfile"),
              let fullPath = rootfile.attribute("full-path"),
              !fullPath.isEmpty else {
            throw ParserError.opfNotFound
        }
        
        return fullPath
    }
    
    // MARK: - OPF Parsing
    
    private struct OPFData {
        let title: String
        let author: String
        let manifest: [String: ManifestItem] // id -> item
        let spine: [String]                  // ordered idrefs
        let coverID: String?
        let tocID: String?                   // EPUB2 NCX id (from <spine toc="...">)
        let navID: String?                   // EPUB3 nav id (manifest item with properties="nav")
        let language: String?                // BCP-47 code from <dc:language>
    }
    
    private struct ManifestItem {
        let id: String
        let href: String
        let mediaType: String
        let properties: String?
    }
    
    private func parseOPF(_ content: String) throws -> OPFData {
        guard let data = content.data(using: .utf8) else {
            throw ParserError.parsingFailed("Cannot convert OPF content to data")
        }
        
        let parser = SimpleXMLParser()
        let root: XMLElement
        do {
            root = try parser.parse(data: data)
        } catch {
            throw ParserError.parsingFailed("Failed to parse OPF XML: \(error.localizedDescription)")
        }
        
        var title = "Unknown Title"
        var author = "Unknown Author"
        
        if let titleEl = root.findFirst("title") {
            let text = titleEl.textContent
            if !text.isEmpty { title = text }
        }
        
        if let creatorEl = root.findFirst("creator") {
            let text = creatorEl.textContent
            if !text.isEmpty { author = text }
        }

        // Extract language from <dc:language> metadata
        var language: String? = nil
        if let langEl = root.findFirst("language") {
            let text = langEl.textContent.trimmingCharacters(in: .whitespacesAndNewlines)
            if !text.isEmpty {
                // Normalize to BCP-47 base code (e.g., "en-US" -> "en", "es-MX" -> "es")
                language = text.components(separatedBy: "-").first?.lowercased()
            }
        }

        var manifest: [String: ManifestItem] = [:]
        var navID: String? = nil
        
        for item in root.findAll("item") {
            guard let id = item.attribute("id"),
                  let href = item.attribute("href") else { continue }
            
            let mediaType = item.attribute("media-type") ?? ""
            let properties = item.attribute("properties")
            
            manifest[id] = ManifestItem(id: id, href: href, mediaType: mediaType, properties: properties)
            
            if properties?.contains("nav") == true {
                navID = id
            }
        }
        
        var spine: [String] = []
        var tocID: String? = nil
        
        if let spineElement = root.findFirst("spine") {
            tocID = spineElement.attribute("toc")
            for itemref in spineElement.children where itemref.name == "itemref" {
                if let idref = itemref.attribute("idref") {
                    spine.append(idref)
                }
            }
        }
        
        let coverID = findCoverID(root: root, manifest: manifest)
        
        return OPFData(
            title: title,
            author: author,
            manifest: manifest,
            spine: spine,
            coverID: coverID,
            tocID: tocID,
            navID: navID,
            language: language
        )
    }
    
    private func findCoverID(root: XMLElement, manifest: [String: ManifestItem]) -> String? {
        for meta in root.findAll("meta") {
            if meta.attribute("name") == "cover",
               let content = meta.attribute("content") {
                return content
            }
        }
        
        for (id, item) in manifest {
            if item.properties?.contains("cover-image") == true { return id }
        }
        
        for (id, item) in manifest {
            if (id.lowercased().contains("cover") || item.href.lowercased().contains("cover")),
               item.mediaType.starts(with: "image/") {
                return id
            }
        }
        
        return nil
    }
    
    // MARK: - TOC Parsing
    
    private struct TOCEntry {
        let title: String
        let contentPath: String
        let order: Int
    }
    
    private func parseTOC(opfData: OPFData, opfDirectory: URL) throws -> [TOCEntry] {
        // EPUB3 nav.xhtml
        if let navID = opfData.navID,
           let navItem = opfData.manifest[navID] {
            let navURL = opfDirectory.appendingPathComponent(navItem.href)
            if fileManager.fileExists(atPath: navURL.path) {
                return try parseNavXHTML(navURL: navURL)
            }
        }
        
        // EPUB2 toc.ncx
        if let tocID = opfData.tocID,
           let tocItem = opfData.manifest[tocID] {
            let ncxURL = opfDirectory.appendingPathComponent(tocItem.href)
            if fileManager.fileExists(atPath: ncxURL.path) {
                return try parseNCX(ncxURL: ncxURL)
            }
        }
        
        return []
    }
    
    private func parseNavXHTML(navURL: URL) throws -> [TOCEntry] {
        let content = try readFileContent(at: navURL)
        let cleaned = cleanXMLForParsing(content)
        let doc = try SwiftSoup.parse(cleaned)
        
        var entries: [TOCEntry] = []
        var order = 0
        
        let tocNav = try doc.select("nav[epub\\:type=toc], nav[role=doc-toc]").first()
        ?? doc.select("nav").first()
        
        if let tocNav {
            let links = try tocNav.select("a[href]")
            for link in links {
                let title = try link.text()
                let href = try link.attr("href")
                if !title.isEmpty && !href.isEmpty {
                    entries.append(TOCEntry(title: title, contentPath: href, order: order))
                    order += 1
                }
            }
        }
        
        return entries
    }
    
    private func parseNCX(ncxURL: URL) throws -> [TOCEntry] {
        let data = try Data(contentsOf: ncxURL)
        let parser = SimpleXMLParser()
        let root = try parser.parse(data: data)
        
        var entries: [TOCEntry] = []
        var order = 0
        
        let navPoints = root.findAll("navPoint")
        for navPoint in navPoints {
            var title = ""
            if let navLabel = navPoint.findFirst("navLabel"),
               let textEl = navLabel.findFirst("text") {
                title = textEl.textContent
            }
            
            var src = ""
            if let contentEl = navPoint.findFirst("content"),
               let srcAttr = contentEl.attribute("src") {
                src = srcAttr
            }
            
            if !title.isEmpty && !src.isEmpty {
                entries.append(TOCEntry(title: title, contentPath: src, order: order))
                order += 1
            }
        }
        
        return entries
    }
    
    // MARK: - Path normalization
    
    private func normalizeHrefToOPFRoot(_ href: String, opfDirectory: URL) -> String {
        // Preserve anchors
        let parts = href.split(separator: "#", maxSplits: 1).map(String.init)
        let filePart = parts.first ?? href
        let anchorPart = (parts.count > 1) ? parts[1] : nil
        
        let resolved = URL(fileURLWithPath: filePart, relativeTo: opfDirectory).standardizedFileURL
        
        let opfPath = opfDirectory.standardizedFileURL.path
        var rel = resolved.path
        if rel.hasPrefix(opfPath) {
            rel = String(rel.dropFirst(opfPath.count))
            rel = rel.trimmingCharacters(in: CharacterSet(charactersIn: "/"))
        } else {
            rel = filePart
        }
        
        if let anchorPart, !anchorPart.isEmpty {
            return "\(rel)#\(anchorPart)"
        }
        return rel
    }
    
    // MARK: - Chapter building
    
    private func buildChaptersFromTOC(tocEntries: [TOCEntry]) -> [ParsedChapter] {
        var chapters: [ParsedChapter] = []
        
        for (index, entry) in tocEntries.enumerated() {
            let nextHref: String? = (index + 1 < tocEntries.count) ? tocEntries[index + 1].contentPath : nil
            var spineItems = [entry.contentPath]
            if let nextHref { spineItems.append(nextHref) }
            
            chapters.append(
                ParsedChapter(
                    id: UUID().uuidString,
                    title: entry.title,
                    spineItems: spineItems,
                    order: index
                )
            )
        }
        
        return chapters
    }
    
    /// ✅ Used when TOC is missing or useless (e.g. only "Start")
    private func buildChaptersFromSpine(opfData: OPFData) -> [ParsedChapter] {
        var chapters: [ParsedChapter] = []
        
        for (index, idref) in opfData.spine.enumerated() {
            guard let item = opfData.manifest[idref] else { continue }
            
            let href = item.href
            let filename = URL(fileURLWithPath: href).lastPathComponent
            let title = filename
                .replacingOccurrences(of: ".xhtml", with: "")
                .replacingOccurrences(of: ".html", with: "")
                .replacingOccurrences(of: "_", with: " ")
            
            chapters.append(
                ParsedChapter(
                    id: UUID().uuidString,
                    title: title.isEmpty ? "Section \(index + 1)" : title,
                    spineItems: [href],
                    order: index
                )
            )
        }
        
        return chapters
    }
    
    // MARK: - Cover Resolution
    
    private func resolveCoverPath(opfData: OPFData, opfDirectory: URL, baseURL: URL) -> String? {
        guard let coverID = opfData.coverID,
              let coverItem = opfData.manifest[coverID] else {
            return nil
        }
        
        let coverURL = opfDirectory.appendingPathComponent(coverItem.href)
        let relativePath = coverURL.path.replacingOccurrences(of: baseURL.path + "/", with: "")
        return relativePath
    }
    
    // MARK: - Language Detection

    /// Detects language from chapter content using NLLanguageRecognizer
    private func detectLanguageFromContent(chapters: [ParsedChapter], opfDirectory: URL) -> String? {
        // Try multiple chapters to find one with enough text (skip titlepages, etc.)
        var combinedText = ""

        for chapter in chapters.prefix(10) {  // Check up to first 10 chapters
            guard let href = chapter.spineItems.first else { continue }

            // Remove any anchor from href
            let filePart = href.components(separatedBy: "#").first ?? href
            let fileURL = opfDirectory.appendingPathComponent(filePart)

            guard let html = try? readFileContent(at: fileURL) else { continue }

            // Strip HTML tags to get plain text
            let plainText = stripHTMLForLanguageDetection(html)

            // Skip chapters with very little content (titlepages, etc.)
            if plainText.count < 500 {
                print("📖 Skipping chapter '\(chapter.title)' for language detection (only \(plainText.count) chars)")
                continue
            }

            combinedText += plainText + " "

            // Once we have enough text, stop collecting
            if combinedText.count >= 5000 {
                break
            }
        }

        // Use collected text for detection
        let sampleText = String(combinedText.prefix(8000))

        guard !sampleText.isEmpty else { return nil }

        // Use Apple's NLLanguageRecognizer
        let recognizer = NLLanguageRecognizer()
        recognizer.processString(sampleText)

        guard let detectedLanguage = recognizer.dominantLanguage else {
            return nil
        }

        // Get confidence - only accept if reasonably confident
        let hypotheses = recognizer.languageHypotheses(withMaximum: 3)
        let confidence = hypotheses[detectedLanguage] ?? 0.0
        print("📖 Language detection: \(detectedLanguage.rawValue) with confidence \(confidence)")

        // Log top 3 hypotheses for debugging
        for (lang, conf) in hypotheses.sorted(by: { $0.value > $1.value }) {
            print("   - \(lang.rawValue): \(String(format: "%.2f", conf))")
        }

        if confidence < 0.6 {
            print("📖 Language detection confidence too low: \(confidence)")
            return nil
        }

        // Return BCP-47 code (NLLanguage.rawValue is already BCP-47)
        return detectedLanguage.rawValue
    }

    /// Strips HTML tags for language detection
    private func stripHTMLForLanguageDetection(_ html: String) -> String {
        var text = html
        // Remove script and style content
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
        // Remove HTML tags
        text = text.replacingOccurrences(
            of: "<[^>]+>",
            with: " ",
            options: .regularExpression
        )
        // Decode common entities
        text = text.replacingOccurrences(of: "&nbsp;", with: " ")
        text = text.replacingOccurrences(of: "&amp;", with: "&")
        text = text.replacingOccurrences(of: "&lt;", with: "<")
        text = text.replacingOccurrences(of: "&gt;", with: ">")
        // Collapse whitespace
        text = text.replacingOccurrences(
            of: "\\s+",
            with: " ",
            options: .regularExpression
        )
        return text.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    // MARK: - Cleanup

    func deleteBook(at path: URL) throws {
        try fileManager.removeItem(at: path)
    }
}

