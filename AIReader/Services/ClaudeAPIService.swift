//
//  ClaudeAPIService.swift
//  AIReader
//
//  Service for interacting with the Claude API.
//

import Foundation

final class ClaudeAPIService {

    static let shared = ClaudeAPIService()

    private let baseURL = "https://api.anthropic.com/v1/messages"
    private let apiVersion = "2023-06-01"
    private let model = "claude-sonnet-4-20250514"

    private init() {}

    // MARK: - API Key

    /// API key loaded from environment variable or Secrets.swift
    private var apiKey: String? {
        // First try environment variable
        if let envKey = ProcessInfo.processInfo.environment["ANTHROPIC_API_KEY"], !envKey.isEmpty {
            return envKey
        }
        // Fall back to Secrets.swift (create this file locally, it's gitignored)
        return APISecrets.anthropicAPIKey
    }

    var hasAPIKey: Bool { apiKey != nil && !apiKey!.isEmpty }

    // MARK: - API Errors

    enum APIError: Error, LocalizedError {
        case noAPIKey
        case invalidResponse
        case httpError(Int, String?)
        case decodingError(Error)
        case networkError(Error)

        var errorDescription: String? {
            switch self {
            case .noAPIKey:
                return "No API key configured. Please add your Claude API key in settings."
            case .invalidResponse:
                return "Invalid response from API"
            case .httpError(let code, let message):
                if let msg = message {
                    return "API error (\(code)): \(msg)"
                }
                return "API error: HTTP \(code)"
            case .decodingError(let error):
                return "Failed to parse response: \(error.localizedDescription)"
            case .networkError(let error):
                return "Network error: \(error.localizedDescription)"
            }
        }
    }

    // MARK: - Response Types

    private struct ClaudeRequest: Encodable {
        let model: String
        let max_tokens: Int
        let system: String?
        let messages: [Message]

        struct Message: Encodable {
            let role: String
            let content: String
        }
    }

    private struct ClaudeResponse: Decodable {
        let content: [ContentBlock]
        let stop_reason: String?

        struct ContentBlock: Decodable {
            let type: String
            let text: String?
        }
    }

    private struct ClaudeErrorResponse: Decodable {
        let error: ErrorDetail

        struct ErrorDetail: Decodable {
            let type: String
            let message: String
        }
    }

    // MARK: - Generate Trailer

    func generateTrailer(
        chapterTitle: String,
        chapterContent: String,
        style: TrailerStyle = .professor,
        language: String? = nil
    ) async throws -> String {

        let systemPrompt = TrailerPrompts.systemPrompt(for: style)
        let userPrompt = TrailerPrompts.buildUserPrompt(
            for: style,
            chapterTitle: chapterTitle,
            chapterContent: chapterContent,
            language: language
        )

        let request = ClaudeRequest(
            model: model,
            max_tokens: 1024,
            system: systemPrompt,
            messages: [
                ClaudeRequest.Message(role: "user", content: userPrompt)
            ]
        )

        guard let key = apiKey else {
            throw APIError.noAPIKey
        }

        var urlRequest = URLRequest(url: URL(string: baseURL)!)
        urlRequest.httpMethod = "POST"
        urlRequest.setValue("application/json", forHTTPHeaderField: "Content-Type")
        urlRequest.setValue(key, forHTTPHeaderField: "x-api-key")
        urlRequest.setValue(apiVersion, forHTTPHeaderField: "anthropic-version")

        do {
            urlRequest.httpBody = try JSONEncoder().encode(request)
        } catch {
            throw APIError.decodingError(error)
        }

        let data: Data
        let response: URLResponse
        do {
            (data, response) = try await URLSession.shared.data(for: urlRequest)
        } catch {
            throw APIError.networkError(error)
        }

        guard let httpResponse = response as? HTTPURLResponse else {
            throw APIError.invalidResponse
        }

        if httpResponse.statusCode != 200 {
            // Try to parse error message
            if let errorResponse = try? JSONDecoder().decode(ClaudeErrorResponse.self, from: data) {
                throw APIError.httpError(httpResponse.statusCode, errorResponse.error.message)
            }
            throw APIError.httpError(httpResponse.statusCode, nil)
        }

        let claudeResponse: ClaudeResponse
        do {
            claudeResponse = try JSONDecoder().decode(ClaudeResponse.self, from: data)
        } catch {
            throw APIError.decodingError(error)
        }

        // Extract text from response
        guard let textBlock = claudeResponse.content.first(where: { $0.type == "text" }),
              let text = textBlock.text else {
            throw APIError.invalidResponse
        }

        return text
    }

    // MARK: - Analyze Chapter Map

    func analyzeChapterMap(blocks: [String], language: String? = nil) async throws -> [ChapterSection] {
        let userPrompt = ChapterMapPrompts.buildUserPrompt(chapterContent: "", blocks: blocks, language: language)

        let request = ClaudeRequest(
            model: model,
            max_tokens: 8192,  // Increased to handle longer chapters with more sections
            system: ChapterMapPrompts.systemPrompt,
            messages: [
                ClaudeRequest.Message(role: "user", content: userPrompt)
            ]
        )

        guard let key = apiKey else {
            throw APIError.noAPIKey
        }

        var urlRequest = URLRequest(url: URL(string: baseURL)!)
        urlRequest.httpMethod = "POST"
        urlRequest.setValue("application/json", forHTTPHeaderField: "Content-Type")
        urlRequest.setValue(key, forHTTPHeaderField: "x-api-key")
        urlRequest.setValue(apiVersion, forHTTPHeaderField: "anthropic-version")

        do {
            urlRequest.httpBody = try JSONEncoder().encode(request)
        } catch {
            throw APIError.decodingError(error)
        }

        let data: Data
        let response: URLResponse
        do {
            (data, response) = try await URLSession.shared.data(for: urlRequest)
        } catch {
            throw APIError.networkError(error)
        }

        guard let httpResponse = response as? HTTPURLResponse else {
            throw APIError.invalidResponse
        }

        if httpResponse.statusCode != 200 {
            if let errorResponse = try? JSONDecoder().decode(ClaudeErrorResponse.self, from: data) {
                throw APIError.httpError(httpResponse.statusCode, errorResponse.error.message)
            }
            throw APIError.httpError(httpResponse.statusCode, nil)
        }

        let claudeResponse: ClaudeResponse
        do {
            claudeResponse = try JSONDecoder().decode(ClaudeResponse.self, from: data)
        } catch {
            throw APIError.decodingError(error)
        }

        guard let textBlock = claudeResponse.content.first(where: { $0.type == "text" }),
              let text = textBlock.text else {
            throw APIError.invalidResponse
        }

        // Parse JSON response
        guard let jsonData = text.data(using: .utf8) else {
            throw APIError.invalidResponse
        }

        let mapData: ChapterMapData
        do {
            mapData = try JSONDecoder().decode(ChapterMapData.self, from: jsonData)
        } catch {
            // Try to extract JSON from response if it contains extra text
            if let jsonStart = text.firstIndex(of: "{"),
               let jsonEnd = text.lastIndex(of: "}") {
                let jsonString = String(text[jsonStart...jsonEnd])
                if let cleanData = jsonString.data(using: .utf8) {
                    mapData = try JSONDecoder().decode(ChapterMapData.self, from: cleanData)
                } else {
                    throw APIError.decodingError(error)
                }
            } else {
                throw APIError.decodingError(error)
            }
        }

        return mapData.sections
    }

    // MARK: - Analyze Chapter Map (Range)

    /// Analyzes a specific range of blocks for progressive loading
    func analyzeChapterMapRange(blocks: [String], startIndex: Int, endIndex: Int, language: String? = nil, bookType: BookType = .unknown) async throws -> [ChapterSection] {
        let userPrompt = ChapterMapPrompts.buildUserPromptForRange(
            blocks: blocks,
            startIndex: startIndex,
            endIndex: endIndex,
            language: language,
            bookType: bookType
        )

        let request = ClaudeRequest(
            model: model,
            max_tokens: 4096,  // Smaller since we're analyzing fewer blocks
            system: ChapterMapPrompts.systemPrompt,
            messages: [
                ClaudeRequest.Message(role: "user", content: userPrompt)
            ]
        )

        guard let key = apiKey else {
            throw APIError.noAPIKey
        }

        var urlRequest = URLRequest(url: URL(string: baseURL)!)
        urlRequest.httpMethod = "POST"
        urlRequest.timeoutInterval = 120  // 120 seconds for partial analysis
        urlRequest.setValue("application/json", forHTTPHeaderField: "Content-Type")
        urlRequest.setValue(key, forHTTPHeaderField: "x-api-key")
        urlRequest.setValue(apiVersion, forHTTPHeaderField: "anthropic-version")

        do {
            urlRequest.httpBody = try JSONEncoder().encode(request)
        } catch {
            throw APIError.decodingError(error)
        }

        let data: Data
        let response: URLResponse
        do {
            (data, response) = try await URLSession.shared.data(for: urlRequest)
        } catch {
            throw APIError.networkError(error)
        }

        guard let httpResponse = response as? HTTPURLResponse else {
            throw APIError.invalidResponse
        }

        if httpResponse.statusCode != 200 {
            if let errorResponse = try? JSONDecoder().decode(ClaudeErrorResponse.self, from: data) {
                throw APIError.httpError(httpResponse.statusCode, errorResponse.error.message)
            }
            throw APIError.httpError(httpResponse.statusCode, nil)
        }

        let claudeResponse: ClaudeResponse
        do {
            claudeResponse = try JSONDecoder().decode(ClaudeResponse.self, from: data)
        } catch {
            throw APIError.decodingError(error)
        }

        guard let textBlock = claudeResponse.content.first(where: { $0.type == "text" }),
              let text = textBlock.text else {
            throw APIError.invalidResponse
        }

        // Parse JSON response
        guard let jsonData = text.data(using: .utf8) else {
            throw APIError.invalidResponse
        }

        let mapData: ChapterMapData
        do {
            mapData = try JSONDecoder().decode(ChapterMapData.self, from: jsonData)
        } catch {
            // Try to extract JSON from response if it contains extra text
            if let jsonStart = text.firstIndex(of: "{"),
               let jsonEnd = text.lastIndex(of: "}") {
                let jsonString = String(text[jsonStart...jsonEnd])
                if let cleanData = jsonString.data(using: .utf8) {
                    mapData = try JSONDecoder().decode(ChapterMapData.self, from: cleanData)
                } else {
                    throw APIError.decodingError(error)
                }
            } else {
                throw APIError.decodingError(error)
            }
        }

        return mapData.sections
    }

    // MARK: - Generate Chapter Overview

    /// Generates a single concise preview for an entire chapter
    func generateChapterOverview(chapterTitle: String, chapterContent: String, language: String? = nil) async throws -> String {
        let languageInstruction: String
        if let lang = language, lang != "en" {
            let langName = Locale(identifier: "en").localizedString(forLanguageCode: lang) ?? lang
            languageInstruction = "CRITICAL: Write the ENTIRE response in \(langName). Not English."
        } else {
            languageInstruction = "Write in the same language as the chapter content."
        }

        let systemPrompt = """
        You write quick chapter previews. Your job is to give readers a glimpse of what they're about to read — like a friend saying "here's what this chapter is about."

        Rules:
        - 3-5 sentences MAX. No more.
        - Simple, everyday words. No academic tone.
        - Be direct. No filler or fluff.
        - State what happens or what ideas appear. Don't analyze or interpret.
        - For fiction: who, what happens, what's at stake. No spoilers.
        - For non-fiction: the main point and key ideas covered.
        - \(languageInstruction)

        FORBIDDEN phrases (never use):
        - "This chapter...", "In this chapter...", "The chapter explores..."
        - "The author...", "The writer...", "We learn..."
        - "delves into", "examines", "explores", "discusses"
        - Any meta-commentary about the text itself
        """

        let userPrompt = """
        Give a quick preview of this chapter in 3-5 sentences:

        Chapter Title: \(chapterTitle)

        Chapter Content:
        \(String(chapterContent.prefix(50000)))

        Remember: 3-5 sentences only. Simple words. Tell me what I'm about to read.
        """

        let request = ClaudeRequest(
            model: model,
            max_tokens: 300,
            system: systemPrompt,
            messages: [
                ClaudeRequest.Message(role: "user", content: userPrompt)
            ]
        )

        guard let key = apiKey else {
            throw APIError.noAPIKey
        }

        var urlRequest = URLRequest(url: URL(string: baseURL)!)
        urlRequest.httpMethod = "POST"
        urlRequest.setValue("application/json", forHTTPHeaderField: "Content-Type")
        urlRequest.setValue(key, forHTTPHeaderField: "x-api-key")
        urlRequest.setValue(apiVersion, forHTTPHeaderField: "anthropic-version")

        do {
            urlRequest.httpBody = try JSONEncoder().encode(request)
        } catch {
            throw APIError.decodingError(error)
        }

        let data: Data
        let response: URLResponse
        do {
            (data, response) = try await URLSession.shared.data(for: urlRequest)
        } catch {
            throw APIError.networkError(error)
        }

        guard let httpResponse = response as? HTTPURLResponse else {
            throw APIError.invalidResponse
        }

        if httpResponse.statusCode != 200 {
            if let errorResponse = try? JSONDecoder().decode(ClaudeErrorResponse.self, from: data) {
                throw APIError.httpError(httpResponse.statusCode, errorResponse.error.message)
            }
            throw APIError.httpError(httpResponse.statusCode, nil)
        }

        let claudeResponse: ClaudeResponse
        do {
            claudeResponse = try JSONDecoder().decode(ClaudeResponse.self, from: data)
        } catch {
            throw APIError.decodingError(error)
        }

        guard let textBlock = claudeResponse.content.first(where: { $0.type == "text" }),
              let text = textBlock.text else {
            throw APIError.invalidResponse
        }

        return text
    }

    // MARK: - Detect Book Type

    func detectBookType(title: String, author: String, sampleContent: String) async throws -> BookType {
        print("📚 [BookType] Starting detection for: \"\(title)\" by \(author)")
        print("📚 [BookType] Sample content length: \(sampleContent.count) chars")

        let systemPrompt = """
        You are a book classifier. Your job is to determine if a book is FICTION or NON-FICTION based on its title, author, and a sample of its content.

        FICTION includes: novels, short stories, poetry, plays, literary fiction, genre fiction (mystery, romance, sci-fi, fantasy, thriller, horror, etc.)

        NON-FICTION includes: biographies, memoirs, history, science, philosophy, self-help, business, academic texts, essays, journalism, technical books, textbooks, how-to guides

        Respond with ONLY one word: either "fiction" or "nonfiction" (no spaces, no punctuation).
        """

        let userPrompt = """
        Classify this book:

        Title: \(title)
        Author: \(author)

        Sample content from the book:
        \(String(sampleContent.prefix(3000)))

        Is this book fiction or nonfiction? Reply with one word only.
        """

        let request = ClaudeRequest(
            model: model,
            max_tokens: 10,
            system: systemPrompt,
            messages: [
                ClaudeRequest.Message(role: "user", content: userPrompt)
            ]
        )

        guard let key = apiKey else {
            throw APIError.noAPIKey
        }

        var urlRequest = URLRequest(url: URL(string: baseURL)!)
        urlRequest.httpMethod = "POST"
        urlRequest.setValue("application/json", forHTTPHeaderField: "Content-Type")
        urlRequest.setValue(key, forHTTPHeaderField: "x-api-key")
        urlRequest.setValue(apiVersion, forHTTPHeaderField: "anthropic-version")

        do {
            urlRequest.httpBody = try JSONEncoder().encode(request)
        } catch {
            throw APIError.decodingError(error)
        }

        let data: Data
        let response: URLResponse
        do {
            (data, response) = try await URLSession.shared.data(for: urlRequest)
        } catch {
            throw APIError.networkError(error)
        }

        guard let httpResponse = response as? HTTPURLResponse else {
            throw APIError.invalidResponse
        }

        if httpResponse.statusCode != 200 {
            if let errorResponse = try? JSONDecoder().decode(ClaudeErrorResponse.self, from: data) {
                throw APIError.httpError(httpResponse.statusCode, errorResponse.error.message)
            }
            throw APIError.httpError(httpResponse.statusCode, nil)
        }

        let claudeResponse: ClaudeResponse
        do {
            claudeResponse = try JSONDecoder().decode(ClaudeResponse.self, from: data)
        } catch {
            throw APIError.decodingError(error)
        }

        guard let textBlock = claudeResponse.content.first(where: { $0.type == "text" }),
              let text = textBlock.text else {
            throw APIError.invalidResponse
        }

        let lowercased = text.lowercased().trimmingCharacters(in: .whitespacesAndNewlines)
        print("📚 [BookType] AI response: \"\(text)\"")

        if lowercased.contains("fiction") && !lowercased.contains("nonfiction") && !lowercased.contains("non-fiction") {
            print("📚 [BookType] ✅ Detected: FICTION")
            return .fiction
        } else if lowercased.contains("nonfiction") || lowercased.contains("non-fiction") {
            print("📚 [BookType] ✅ Detected: NON-FICTION")
            return .nonFiction
        }

        print("📚 [BookType] ⚠️ Could not determine, returning UNKNOWN")
        return .unknown
    }
}
