//
//  ChapterMapPrompts.swift
//  AIReader
//
//  Configuration file for Chapter Map AI analysis prompts.
//

import Foundation

enum ChapterMapPrompts {

    static let systemPrompt = """
    You are an expert at analyzing text structure. You identify natural topic breaks in content \
    and create clear, specific section titles. You honestly assess which sections are essential \
    to understanding vs which are supporting material that can be skimmed. You create digestible, \
    manageable sections that help readers process information in small chunks.
    """

    // MARK: - Book-Type Specific Classification Rules

    /// Classification rules for FICTION books
    static let fictionClassificationRules = """
    Rules for classification (FICTION):

    ESSENTIAL — mark as essential if it:
    - Advances the main plot (key events, turning points, climaxes)
    - Reveals important character information (motivations, secrets, transformations)
    - Contains crucial dialogue that changes relationships or reveals truths
    - Introduces or resolves major conflicts
    - Shows pivotal decisions or actions by main characters
    - Contains twists, surprises, or revelations the reader must know

    SKIPPABLE — mark as skippable ONLY if it:
    - Describes settings/scenery at length without plot relevance → reason: "description"
    - Contains internal monologue that repeats known feelings → reason: "repetition"
    - Shows routine actions (travel, meals, sleep) without significance → reason: "transition"
    - Provides backstory that's interesting but not essential → reason: "backstory"
    - Includes secondary character scenes that don't affect the main plot → reason: "side-scene"
    - Contains extended dialogue that's atmospheric but not plot-critical → reason: "atmosphere"

    TRICKY CASES for fiction:
    - Action scenes are usually ESSENTIAL (plot advancement)
    - Dream sequences: ESSENTIAL if prophetic/symbolic, SKIPPABLE if just atmosphere
    - Flashbacks: ESSENTIAL if they explain current motivations, SKIPPABLE if just background
    - Romance subplots: ESSENTIAL if they affect main plot, SKIPPABLE if purely decorative

    Valid reasons for skippable: "description", "backstory", "transition", "repetition", "side-scene", "atmosphere"
    """

    /// Classification rules for NON-FICTION books
    static let nonFictionClassificationRules = """
    Rules for classification (NON-FICTION):

    ESSENTIAL — mark as essential if it:
    - States a main argument, thesis, or key claim
    - Introduces the chapter's central question or purpose
    - Presents evidence that directly proves the main point
    - Contains core concepts the reader MUST understand to follow the rest
    - Presents key conclusions, findings, or insights
    - Defines terms that are crucial to understanding the argument

    SKIPPABLE — mark as skippable ONLY if it:
    - Provides historical background that supports but isn't the main point → reason: "background"
    - Gives extended examples illustrating an already-stated idea → reason: "example"
    - Contains lengthy quotations or citations → reason: "quotation"
    - Goes on tangents or elaborates beyond what's necessary → reason: "tangent"
    - Repeats ideas already covered in different words → reason: "repetition"
    - Provides context that's helpful but not required → reason: "context"
    - Defines secondary terms not critical to the main argument → reason: "definition"

    TRICKY CASES for non-fiction:
    - Opening paragraphs often state the thesis → usually ESSENTIAL
    - Anecdotes that INTRODUCE a concept → ESSENTIAL
    - Anecdotes that ILLUSTRATE an already-stated concept → SKIPPABLE
    - Statistics that PROVE the main argument → ESSENTIAL
    - Statistics that are just additional support → SKIPPABLE
    - Case studies: ESSENTIAL if they're the main evidence, SKIPPABLE if they're just examples

    Valid reasons for skippable: "background", "example", "quotation", "tangent", "repetition", "context", "definition"
    """

    /// Generic classification rules (fallback for unknown book type)
    static let genericClassificationRules = """
    Rules for classification:
    ESSENTIAL if it: states a main argument, key claim, core idea, or advances the narrative in a crucial way
    SKIPPABLE if it: provides background, examples, extended quotations, tangents, or repetition

    Valid reasons for skippable: "background", "example", "quotation", "tangent", "repetition", "context", "description"
    """

    static let userPrompt = """
    Analyze this chapter and break it into digestible sections. Each paragraph is numbered [1], [2], etc.

    IMPORTANT: This chapter has {TOTAL_PARAGRAPHS} paragraphs total. You MUST create sections that cover the ENTIRE chapter from paragraph [1] through paragraph [{TOTAL_PARAGRAPHS}]. Do not stop early.

    For each section, identify:
    1. The paragraph number where it starts
    2. A short, specific title (4-8 words)
    3. Whether it's "essential" or "skippable"
    4. A summary (ALL sections get summaries — length varies by type)

    {CHAPTER_CONTENT}

    Rules for section LENGTH (important!):
    - Each section should be SUBSTANTIAL: 5-10 paragraphs
    - Group related content together into coherent chunks
    - Aim for 4-8 sections per chapter
    - Sections should cover complete ideas or narrative beats

    IMPORTANT — SKIP very short content:
    - Do NOT create separate sections for paragraphs with only 1-2 sentences
    - Merge short paragraphs into adjacent sections instead
    - If content is just a brief transition or single thought, include it in the previous or next section
    - Only create a section when there's enough substance to warrant a summary

    Rules for titles:
    - Be specific, not vague. "Why the 1920s economy collapsed" not "Historical context"
    - 4-8 words that tell the reader exactly what this section covers

    Rules for classification (IMPORTANT — read carefully):
    - Classify based on WHAT THE CONTENT SAYS, not where it appears
    - Opening paragraphs are often THE MOST IMPORTANT — they frequently state the thesis or main argument

    ESSENTIAL — mark as essential if it:
    - States a main argument, thesis, or key claim
    - Introduces the chapter's central question or purpose
    - Contains the core ideas the reader MUST understand
    - Presents key conclusions or insights

    SKIPPABLE — mark as skippable ONLY if it:
    - Provides background context that supports but isn't the main point
    - Gives extended examples illustrating an already-stated idea
    - Contains lengthy quotations or citations
    - Goes on tangents or elaborates beyond what's necessary
    - Repeats ideas already covered

    NEVER auto-classify based on position. A paragraph at the start can be essential. A paragraph in the middle can be skippable.
    Be honest — often only 40-60% is truly essential, but the essential parts can be ANYWHERE.

    SKIP these — do NOT create sections for:
    - Chapter titles, subtitles, or headings that are just titles
    - Opening markers like "Chapter 1" or "Introduction"
    - Any paragraph that is ONLY a title/heading with no actual content
    Start your first section at the first paragraph with real content.

    Rules for summaries (ALL sections get summaries):

    LENGTH by type:
    - SKIPPABLE sections: 2-3 sentences, 30-50 words (brief context for what you're skipping)
    - ESSENTIAL sections: 4-6 sentences, 60-100 words (fuller overview of the key points)

    CRITICAL RULE — NO LAZY SUMMARIES:
    - There is NO SUCH THING as a section with "no substantive content"
    - Every section says SOMETHING. Find it and summarize it.
    - Read the actual words. What claim is being made? What idea is expressed? Summarize THAT.

    FORBIDDEN lazy patterns (NEVER use these):
      * "Basic chapter markers...", "Chapter opening...", "Introduction heading..."
      * "Sets up the chapter structure...", "Contains no substantive content..."
      * "Opening paragraph that introduces...", "Preliminary material..."
      * Any summary that describes the section's ROLE instead of its CONTENT

    STYLE (same for both):
    - Every sentence must contain ACTUAL INFORMATION from the content — no wasted words
    - Jump straight into the substance. No meta-framing.
    - Write as if you're explaining the idea itself to a friend
    - Plain language, no academic tone

    FORBIDDEN meta-patterns (never use):
      * "This section...", "This chapter...", "This passage..."
      * "The author...", "The writer...", or any author name
      * "Here we learn...", "The following discusses...", "It explains..."
      * "addresses", "argues", "explains", "discusses", "examines", "explores", "outlines"

    Don't describe what the text DOES — state what it SAYS.

    BAD: "Basic chapter markers and introduction heading. Sets up the chapter structure."
    BAD: "This section explains how textbooks shape our view of science."
    GOOD: "Our image of science comes from textbooks, but textbooks are designed to persuade — not to show how science actually works. They're like tourist brochures: polished, but misleading."

    Return ONLY valid JSON in this exact format:
    {
      "sections": [
        {
          "blockIndex": 1,
          "title": "Short Specific Title",
          "type": "essential",
          "reason": null,
          "summary": "Science doesn't progress in a straight line. New theories don't just add to old ones — they replace them entirely. What counts as a valid question, a good explanation, or solid evidence changes when the underlying framework shifts. This means scientific revolutions aren't just about new facts. They're about new ways of seeing the world that make the old ways look not just wrong, but incomprehensible."
        },
        {
          "blockIndex": 4,
          "title": "Another Specific Title",
          "type": "skippable",
          "reason": "background",
          "summary": "Textbooks make science look like a straight line of progress, but that's not how discoveries happen. Most breakthroughs came from accidents, dead ends, and ideas that seemed crazy at the time."
        }
      ]
    }

    Valid reasons for skippable: "background", "example", "quotation", "tangent", "repetition", "context", "definition"

    CRITICAL — FULL COVERAGE REQUIRED:
    - Your sections must cover ALL {TOTAL_PARAGRAPHS} paragraphs
    - The last section you create should include content through paragraph [{TOTAL_PARAGRAPHS}]
    - If you run out of distinct topics, the final section can be larger (up to 8-10 paragraphs)
    - DO NOT stop at paragraph 30 if there are 50 paragraphs — continue to the end
    - Every paragraph must belong to a section. No orphaned content.

    Analyze now:
    """

    /// Extracts paragraphs from HTML and formats them with indices for AI analysis
    static func buildUserPrompt(chapterContent: String, blocks: [String], language: String? = nil) -> String {
        // Build numbered paragraph list and count non-empty paragraphs
        var numberedContent = "Chapter paragraphs:\n\n"
        var paragraphCount = 0

        for (index, block) in blocks.enumerated() {
            let plainText = stripHTMLTags(from: block)
            let trimmed = plainText.trimmingCharacters(in: .whitespacesAndNewlines)
            if !trimmed.isEmpty {
                paragraphCount += 1
                numberedContent += "[\(index + 1)] \(trimmed)\n\n"
            }
        }

        // Increased limit to handle longer chapters (roughly 50,000 chars ~ 12,000 tokens)
        let maxChars = 50000
        if numberedContent.count > maxChars {
            numberedContent = String(numberedContent.prefix(maxChars)) + "\n[content truncated - but you must still cover all \(paragraphCount) paragraphs]"
        }

        // Replace placeholders with actual values
        var prompt = userPrompt
            .replacingOccurrences(of: "{CHAPTER_CONTENT}", with: numberedContent)
            .replacingOccurrences(of: "{TOTAL_PARAGRAPHS}", with: "\(paragraphCount)")

        // Append language instruction if not English
        if let lang = language, lang != "en" {
            let langName = languageDisplayName(for: lang)
            prompt += "\n\nCRITICAL: Write ALL section titles and summaries in \(langName). The JSON keys remain in English, but all text content (titles, summaries) must be in \(langName). Output only the JSON, no preamble."
        }

        return prompt
    }

    /// Builds a prompt for analyzing a specific range of blocks (for progressive loading)
    /// - Parameters:
    ///   - blocks: All blocks from the chapter
    ///   - startIndex: 0-based start index (inclusive)
    ///   - endIndex: 0-based end index (exclusive)
    ///   - language: Optional BCP-47 language code
    ///   - bookType: The type of book (fiction, nonFiction, or unknown)
    /// - Returns: The formatted prompt for the AI
    static func buildUserPromptForRange(blocks: [String], startIndex: Int, endIndex: Int, language: String? = nil, bookType: BookType = .unknown) -> String {
        let rangeBlocks = Array(blocks[startIndex..<min(endIndex, blocks.count)])
        var numberedContent = "Chapter section (paragraphs \(startIndex + 1) to \(min(endIndex, blocks.count))):\n\n"

        for (offset, block) in rangeBlocks.enumerated() {
            let globalIndex = startIndex + offset + 1  // 1-based index
            let plainText = stripHTMLTags(from: block)
            let trimmed = plainText.trimmingCharacters(in: .whitespacesAndNewlines)
            if !trimmed.isEmpty {
                numberedContent += "[\(globalIndex)] \(trimmed)\n\n"
            }
        }

        let rangeCount = min(endIndex, blocks.count) - startIndex

        // Build language instruction if needed
        var languageInstruction = ""
        if let lang = language, lang != "en" {
            let langName = languageDisplayName(for: lang)
            languageInstruction = "\n\nCRITICAL: Write ALL section titles and summaries in \(langName). The JSON keys remain in English, but all text content must be in \(langName). Output only the JSON, no preamble."
        }

        // Select classification rules based on book type
        let classificationRules: String
        let bookTypeLabel: String
        switch bookType {
        case .fiction:
            classificationRules = fictionClassificationRules
            bookTypeLabel = "This is a FICTION book."
        case .nonFiction:
            classificationRules = nonFictionClassificationRules
            bookTypeLabel = "This is a NON-FICTION book."
        case .unknown:
            classificationRules = genericClassificationRules
            bookTypeLabel = ""
        }

        let rangePrompt = """
        Analyze this PORTION of a chapter (paragraphs \(startIndex + 1) to \(min(endIndex, blocks.count))) and break it into digestible sections.
        \(bookTypeLabel.isEmpty ? "" : "\n\(bookTypeLabel)\n")
        For each section, identify:
        1. The paragraph number where it starts (use the [N] numbers shown)
        2. A short, specific title (4-8 words)
        3. Whether it's "essential" or "skippable"
        4. A summary (ALL sections get summaries)

        \(numberedContent)

        Rules for section LENGTH:
        - Each section should be SUBSTANTIAL: 5-10 paragraphs
        - Group related content together into coherent chunks
        - Aim for natural topic breaks with complete ideas
        - Do NOT create sections for very short content (1-2 sentences) — merge them into adjacent sections

        CRITICAL — NEVER create sections for these (SKIP ENTIRELY):
        - Chapter titles, subtitles, or headings (e.g., "Chapter 3", "Si dà marito a una bambina", "Introduction")
        - Any paragraph that contains ONLY a title with no substantive content
        - Opening markers, decorative text, or image captions
        - Footnotes, endnotes, or reference markers

        IMPORTANT: If paragraph [1] is just a chapter title or heading, your FIRST section must start at paragraph [2] or later.
        DO NOT create a section that summarizes "the title introduces the theme" — that is WRONG.
        Only create sections for paragraphs with ACTUAL narrative or explanatory content.

        Rules for titles:
        - Be specific, not vague. "Why the 1920s economy collapsed" not "Historical context"
        - 4-8 words that tell the reader exactly what this section covers

        \(classificationRules)

        Rules for summaries:
        - SKIPPABLE: 2-3 sentences (30-50 words)
        - ESSENTIAL: 4-6 sentences (60-100 words)
        - State what the text SAYS, not what it DOES
        - No meta-language ("This section...", "The author...")

        Return ONLY valid JSON:
        {
          "sections": [
            {
              "blockIndex": \(startIndex + 2),
              "title": "Short Specific Title",
              "type": "essential",
              "reason": null,
              "summary": "The actual content summarized directly. This is the main point being made. Include 4-6 sentences for essential sections."
            },
            {
              "blockIndex": \(startIndex + 10),
              "title": "Another Section Title",
              "type": "skippable",
              "reason": "background",
              "summary": "Brief context about supporting material. Include 2-3 sentences for skippable sections."
            }
          ]
        }

        NOTE: The example above starts at blockIndex \(startIndex + 2) because block \(startIndex + 1) might be a title. Each section covers ~5-10 paragraphs. Adjust based on actual content.

        IMPORTANT: ALL sections (both essential AND skippable) MUST have summaries. Never return null or empty summaries.

        Cover all \(rangeCount) paragraphs in this range. Analyze now:\(languageInstruction)
        """

        return rangePrompt
    }

    /// Legacy method for backward compatibility
    static func buildUserPrompt(chapterContent: String, language: String? = nil) -> String {
        // Split by common paragraph patterns for basic block extraction
        let blocks = chapterContent
            .components(separatedBy: "\n\n")
            .filter { !$0.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }

        return buildUserPrompt(chapterContent: chapterContent, blocks: blocks, language: language)
    }

    /// Converts BCP-47 code to human-readable language name
    static func languageDisplayName(for code: String) -> String {
        let locale = Locale(identifier: "en")
        return locale.localizedString(forLanguageCode: code) ?? code
    }

    /// Strips HTML tags from a string
    private static func stripHTMLTags(from html: String) -> String {
        var text = html
        // Remove script and style tags with content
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
        // Remove all HTML tags
        text = text.replacingOccurrences(
            of: "<[^>]+>",
            with: "",
            options: .regularExpression
        )
        // Decode common entities
        text = text.replacingOccurrences(of: "&nbsp;", with: " ")
        text = text.replacingOccurrences(of: "&amp;", with: "&")
        text = text.replacingOccurrences(of: "&lt;", with: "<")
        text = text.replacingOccurrences(of: "&gt;", with: ">")
        text = text.replacingOccurrences(of: "&quot;", with: "\"")
        text = text.replacingOccurrences(of: "&#39;", with: "'")
        text = text.replacingOccurrences(of: "&apos;", with: "'")
        text = text.replacingOccurrences(of: "&mdash;", with: "—")
        text = text.replacingOccurrences(of: "&ndash;", with: "–")
        // Normalize whitespace
        text = text.replacingOccurrences(
            of: "\\s+",
            with: " ",
            options: .regularExpression
        )
        return text.trimmingCharacters(in: .whitespacesAndNewlines)
    }
}

// MARK: - Section Data Model

struct ChapterSection: Codable, Identifiable {
    var id: Int { blockIndex }
    let blockIndex: Int
    let title: String
    let type: SectionType
    let reason: String?
    let summary: String?

    enum SectionType: String, Codable {
        case essential
        case skippable
    }
}

struct ChapterMapData: Codable {
    let sections: [ChapterSection]
}
