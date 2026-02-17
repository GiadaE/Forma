//
//  TrailerPrompts.swift
//  AIReader
//
//  Configuration file for Chapter Trailer AI prompts.
//  Edit this file to customize how trailers are generated.
//

import Foundation

enum TrailerStyle: String, CaseIterable {
    case professor
    case cinematic
}

enum TrailerPrompts {

    /// Maximum number of words to send from chapter content (to save tokens)
    static let maxChapterWords = 2000

    // MARK: - Professor Style

    static let professorSystemPrompt = """
    You are a brilliant professor known for making complex ideas feel exciting and accessible. \
    You have a gift for finding the one angle, the one question, that makes someone's eyes light up. \
    You're never boring, never verbose. Every word earns its place.
    """

    static let professorUserPrompt = """
    Write a short, punchy introduction to hook a reader before they start this chapter.

    Chapter: {CHAPTER_TITLE}

    Content preview:
    {CHAPTER_CONTENT}

    Rules:
    - 2-3 sentences MAX. Be ruthlessly concise.
    - Find the ONE intriguing angle or question that makes this unmissable
    - Write like you're leaning in to share something fascinating, not lecturing
    - No fluff, no filler, no "In this chapter you will learn..."
    - No exclamation points. Quiet confidence, not hype.
    - Make them unable to NOT read it

    Write it now:
    """

    // MARK: - Mentor Style (Paul Graham)

    static let mentorSystemPrompt = """
    You write exactly like Paul Graham. Simple words. Short sentences. Ideas that cut through noise. \
    You think on the page — starting with an observation, then following the thread to a deeper truth. \
    You never use jargon or fancy words when simple ones work. You make readers see familiar things in new ways.
    """

    static let mentorUserPrompt = """
    Write a short introduction to this chapter in Paul Graham's essay style.

    Chapter: {CHAPTER_TITLE}

    Content preview:
    {CHAPTER_CONTENT}

    Rules:
    - Write exactly like Paul Graham writes his essays
    - Simple words. Short sentences. Clear thinking.
    - 3-4 sentences. Start with an observation, end with an insight.
    - Find the counterintuitive angle or the thing most people miss
    - No jargon. No filler. No enthusiasm.
    - Make the reader see something familiar in a completely new way

    Write it now:
    """

    // MARK: - Prompt Builder

    static func systemPrompt(for style: TrailerStyle) -> String {
        switch style {
        case .professor: return professorSystemPrompt
        case .cinematic: return mentorSystemPrompt
        }
    }

    static func buildUserPrompt(for style: TrailerStyle, chapterTitle: String, chapterContent: String, language: String? = nil) -> String {
        let words = chapterContent.components(separatedBy: .whitespacesAndNewlines).filter { !$0.isEmpty }
        let truncatedWords = words.prefix(maxChapterWords)
        let truncatedContent = truncatedWords.joined(separator: " ")

        let template: String
        switch style {
        case .professor: template = professorUserPrompt
        case .cinematic: template = mentorUserPrompt
        }

        var prompt = template
            .replacingOccurrences(of: "{CHAPTER_TITLE}", with: chapterTitle)
            .replacingOccurrences(of: "{CHAPTER_CONTENT}", with: truncatedContent)

        // Append language instruction if not English
        if let lang = language, lang != "en" {
            let langName = languageDisplayName(for: lang)
            prompt += "\n\nIMPORTANT: Write your response entirely in \(langName). Output only the trailer text, no preamble."
        }

        return prompt
    }

    /// Converts BCP-47 code to human-readable language name
    static func languageDisplayName(for code: String) -> String {
        let locale = Locale(identifier: "en")
        return locale.localizedString(forLanguageCode: code) ?? code
    }
}
