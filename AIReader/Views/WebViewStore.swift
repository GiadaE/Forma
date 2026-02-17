//
//  WebViewStore.swift
//  AIReader
//
//  WebView management for EPUB chapter display.
//  Handles HTML generation, block extraction, and section injection.
//

import SwiftUI
import WebKit

// MARK: - WebView Store

@Observable
final class WebViewStore: NSObject, WKNavigationDelegate, WKScriptMessageHandler {
    let webView: WKWebView

    /// Callback when a section's read state changes
    var onSectionReadToggle: ((Int, Bool) -> Void)?

    /// Callback when user scrolls near end of analyzed content
    var onNeedMoreSections: (() -> Void)?

    /// Track the last analyzed block index for scroll detection
    var lastAnalyzedBlockIndex: Int = 0

    override init() {
        let config = WKWebViewConfiguration()
        config.preferences.setValue(true, forKey: "allowFileAccessFromFileURLs")
        config.preferences.isTextInteractionEnabled = true

        // Create user content controller for message handling
        let contentController = WKUserContentController()
        config.userContentController = contentController

        self.webView = WKWebView(frame: .zero, configuration: config)
        super.init()

        // Register message handlers
        contentController.add(self, name: "sectionRead")
        contentController.add(self, name: "needMoreSections")

        webView.navigationDelegate = self
        webView.backgroundColor = .systemBackground
        webView.isOpaque = false
        webView.scrollView.backgroundColor = .systemBackground
    }

    // MARK: - WKScriptMessageHandler

    func userContentController(_ userContentController: WKUserContentController, didReceive message: WKScriptMessage) {
        print("🟣 WKScriptMessage received: \(message.name)")
        if message.name == "sectionRead",
           let body = message.body as? [String: Any],
           let blockIndex = body["blockIndex"] as? Int,
           let isRead = body["isRead"] as? Bool {
            print("📱 Section \(blockIndex) marked as \(isRead ? "read" : "unread")")
            onSectionReadToggle?(blockIndex, isRead)
        } else if message.name == "needMoreSections" {
            print("📜 WebView requested more sections, callback exists: \(onNeedMoreSections != nil)")
            onNeedMoreSections?()
        }
    }

    /// Unified loader that supports:
    /// - normal XHTML text chapters (wrapped, styled)
    /// - SVG title/cover pages (load RAW file to preserve xlink image resolution)
    /// - no /tmp rendered HTML (write next to the chapter file to avoid blank regressions)
    /// - optional section markers for chapter map view
    /// - progressive loading with analyzedUpToIndex and totalBlocks
    func loadChapter(_ chapter: Chapter, contentRootURL: URL, bookRootURL: URL, sections: [ChapterSection] = [], readSections: Set<Int> = [], analyzedUpToIndex: Int = 0, totalBlocks: Int = 0, titlesOnly: Bool = false) {
        // Store for scroll detection
        self.lastAnalyzedBlockIndex = analyzedUpToIndex
        guard let href = chapter.spineItems.first else {
            print("❌ No href in spineItems")
            return
        }

        let (file, anchor) = parseHref(href)

        let fileURL = contentRootURL.appendingPathComponent(file)
        print("📄 Resolved file URL:", fileURL.path)
        print("📄 File exists:", FileManager.default.fileExists(atPath: fileURL.path))

        guard FileManager.default.fileExists(atPath: fileURL.path) else {
            print("❌ Missing file on disk. contentRootURL might be wrong or href might be wrong.")
            return
        }

        guard let raw = readTextFile(fileURL) else {
            print("❌ Failed to read XHTML as text")
            return
        }

        print("🧾 Raw HTML length:", raw.count)
        print("🧾 Raw HTML preview:\n", raw.prefix(250))

        let body = extractBody(from: raw) ?? raw
        print("🫀 Body length:", body.count)
        print("🫀 Body preview:\n", body.prefix(250))

        // DEBUG: Log HTML structure around images to identify caption markup
        debugLogImageContext(in: body)

        // ✅ SVG pages must be loaded raw (wrapping can break <image xlink:href="...">)
        let isSVGPage = body.range(of: "<svg", options: .caseInsensitive) != nil
        if isSVGPage {
            print("🖼️ Detected SVG page — loading RAW XHTML file directly")
            webView.loadFileURL(fileURL, allowingReadAccessTo: bookRootURL)
            return
        }

        // Normal chapter processing
        // Determine end boundary from spineItems[1] if it's in the same file
        var endAnchor: String? = nil
        if chapter.spineItems.count > 1 {
            let (nextFile, nextAnchor) = parseHref(chapter.spineItems[1])
            // Only use as boundary if it's the same file (or empty file means same file with just anchor)
            if nextFile == file || nextFile.isEmpty {
                endAnchor = nextAnchor
                print("📍 Using end boundary from next chapter: \(chapter.spineItems[1])")
            }
        }

        var sectionHTML: String
        if let anchor {
            sectionHTML = extractFromAnchor(anchor, html: body, endAnchor: endAnchor)
        } else if let endAnchor {
            // No start anchor but has end anchor - extract from beginning to end anchor
            sectionHTML = extractFromAnchor("", html: body, endAnchor: endAnchor)
            // Actually for this case, we need a different approach - extract up to the anchor
            if let range = body.range(of: "id=\"\(endAnchor)\"", options: .caseInsensitive) ??
               body.range(of: "id='\(endAnchor)'", options: .caseInsensitive) {
                var idx = range.lowerBound
                while idx > body.startIndex {
                    idx = body.index(before: idx)
                    if body[idx] == "<" {
                        sectionHTML = String(body[..<idx])
                        print("✂️ Extracted from start to end anchor '\(endAnchor)'")
                        break
                    }
                }
            } else {
                sectionHTML = body
            }
        } else {
            sectionHTML = body
        }

        print("✂️ Section length:", sectionHTML.count)

        // Inject section markers and progress bar if in map mode (totalBlocks > 0)
        let isMapMode = totalBlocks > 0
        if isMapMode {
            sectionHTML = injectSectionMarkers(into: sectionHTML, sections: sections, readSections: readSections, analyzedUpToIndex: analyzedUpToIndex, totalBlocks: totalBlocks, titlesOnly: titlesOnly)
            print("📍 Injected \(sections.count) section markers (map mode, \(totalBlocks) total blocks, titlesOnly: \(titlesOnly))")
        }

        let finalHTML = wrap(sectionHTML, withMapStyles: isMapMode, analyzedUpToIndex: analyzedUpToIndex, totalBlocks: totalBlocks)
        print("📦 Final HTML length:", finalHTML.count)

        // ✅ IMPORTANT: Write rendered HTML next to the chapter file (NOT /tmp)
        let chapterDir = fileURL.deletingLastPathComponent()
        guard let renderedURL = writeRenderedHTML(finalHTML, nextTo: fileURL, in: chapterDir) else {
            print("❌ Failed to write rendered HTML")
            return
        }

        print("📦 Loading rendered HTML:", renderedURL.path)

        // ✅ Load with read access to the entire book root so CSS/images/fonts work
        webView.loadFileURL(renderedURL, allowingReadAccessTo: bookRootURL)
    }

    // MARK: - Helpers

    func parseHref(_ href: String) -> (file: String, anchor: String?) {
        let components = href.components(separatedBy: "#")
        let file = components.first ?? href
        let anchor = components.count > 1 ? components[1] : nil
        return (file, anchor)
    }

    private func readTextFile(_ url: URL) -> String? {
        if let s = try? String(contentsOf: url, encoding: .utf8) { return s }
        if let s = try? String(contentsOf: url, encoding: .isoLatin1) { return s }
        if let data = try? Data(contentsOf: url), let s = String(data: data, encoding: .utf8) { return s }
        return nil
    }

    private func extractBody(from html: String) -> String? {
        guard let bodyStart = html.range(of: "<body", options: .caseInsensitive),
              let tagEnd = html.range(of: ">", range: bodyStart.upperBound..<html.endIndex),
              let bodyEnd = html.range(of: "</body>", options: .caseInsensitive) else {
            return nil
        }
        return String(html[tagEnd.upperBound..<bodyEnd.lowerBound])
    }

    func extractFromAnchor(_ id: String, html: String, endAnchor: String? = nil) -> String {
        let patterns = [
            "id=\"\(id)\"",
            "id='\(id)'"
        ]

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

        guard let start = startIdx else {
            print("⚠️ Anchor not found:", id)
            return html
        }

        // Find end boundary if endAnchor is provided
        var endIdx: String.Index = html.endIndex
        if let endAnchor = endAnchor {
            let endPatterns = [
                "id=\"\(endAnchor)\"",
                "id='\(endAnchor)'"
            ]

            for pattern in endPatterns {
                if let range = html.range(of: pattern, options: .caseInsensitive, range: start..<html.endIndex) {
                    // Find the opening < of the tag containing this id
                    var idx = range.lowerBound
                    while idx > start {
                        idx = html.index(before: idx)
                        if html[idx] == "<" {
                            endIdx = idx
                            print("✂️ Found end anchor '\(endAnchor)' - trimming content at boundary")
                            break
                        }
                    }
                    break
                }
            }
        }

        return String(html[start..<endIdx])
    }

    /// DEBUG: Logs HTML context around images to identify caption/note markup
    private func debugLogImageContext(in html: String) {
        // Find all <img> tags and log surrounding context
        let imgPattern = "<img[^>]*>"
        guard let regex = try? NSRegularExpression(pattern: imgPattern, options: .caseInsensitive) else { return }

        let matches = regex.matches(in: html, range: NSRange(html.startIndex..., in: html))

        print("\n🖼️ DEBUG: Found \(matches.count) images in chapter")

        for (index, match) in matches.prefix(3).enumerated() {  // Only log first 3 images
            guard let range = Range(match.range, in: html) else { continue }

            // Get context: 200 chars before and 300 chars after the image
            let imgStart = range.lowerBound
            let imgEnd = range.upperBound

            let contextStart = html.index(imgStart, offsetBy: -200, limitedBy: html.startIndex) ?? html.startIndex
            let contextEnd = html.index(imgEnd, offsetBy: 300, limitedBy: html.endIndex) ?? html.endIndex

            let context = String(html[contextStart..<contextEnd])

            print("\n🖼️ IMAGE \(index + 1) CONTEXT:")
            print("----------------------------------------")
            print(context)
            print("----------------------------------------")
        }
    }

    /// Writes rendered HTML beside the chapter file (same folder subtree) to avoid WKWebView blank regressions.
    private func writeRenderedHTML(_ html: String, nextTo chapterFileURL: URL, in directory: URL) -> URL? {
        let baseName = chapterFileURL.deletingPathExtension().lastPathComponent
        let outURL = directory.appendingPathComponent("\(baseName)-rendered.html")

        do {
            try html.write(to: outURL, atomically: true, encoding: .utf8)
            return outURL
        } catch {
            print("❌ Render write failed:", error.localizedDescription)
            return nil
        }
    }

    private func wrap(_ body: String, withMapStyles: Bool = false, analyzedUpToIndex: Int = 0, totalBlocks: Int = 0) -> String {
        let needsMoreContent = analyzedUpToIndex > 0 && analyzedUpToIndex < totalBlocks
        let mapStyles = withMapStyles ? """
            /* Section marker styles */
            .section-marker {
              margin: 24px 0 16px 0;
              padding: 12px 16px;
              border-radius: 8px;
              font-family: -apple-system, system-ui, sans-serif;
            }
            .section-marker.essential {
              background: linear-gradient(135deg, rgba(76, 175, 80, 0.15), rgba(76, 175, 80, 0.08));
              border-left: 3px solid #4CAF50;
            }
            .section-marker.skippable {
              background: linear-gradient(135deg, rgba(158, 158, 158, 0.12), rgba(158, 158, 158, 0.06));
              border-left: 3px solid #9E9E9E;
            }
            .section-marker .section-title {
              font-size: 14px;
              font-weight: 600;
              margin: 0 0 4px 0;
              color: #333;
            }
            .section-marker.essential .section-title {
              color: #2E7D32;
            }
            .section-marker.skippable .section-title {
              color: #616161;
            }
            .section-marker .section-label {
              font-size: 10px;
              font-weight: 500;
              text-transform: uppercase;
              letter-spacing: 0.5px;
              margin: 0;
            }
            .section-marker.essential .section-label {
              color: #4CAF50;
            }
            .section-marker.skippable .section-label {
              color: #9E9E9E;
            }
            .section-marker .section-reason {
              font-size: 11px;
              color: #757575;
              margin: 2px 0 0 0;
              font-style: italic;
            }
            /* Summary styles */
            .section-marker .section-summary {
              font-size: 17px;
              color: #444;
              margin: 10px 0 0 0;
              padding: 10px 12px;
              background: rgba(255, 255, 255, 0.6);
              border-radius: 6px;
              line-height: 1.6;
            }
            .section-marker.essential .section-summary {
              background: rgba(76, 175, 80, 0.08);
              color: #2E4A2F;
            }
            .section-marker.skippable .section-summary {
              font-style: italic;
              color: #555;
            }
            /* Expand/collapse button */
            .section-marker .expand-btn {
              display: inline-block;
              margin-top: 12px;
              padding: 8px 16px;
              font-size: 13px;
              font-weight: 500;
              color: #666;
              background: rgba(255, 255, 255, 0.8);
              border: 1px solid #ddd;
              border-radius: 20px;
              cursor: pointer;
              transition: all 0.2s ease;
            }
            .section-marker .expand-btn:active {
              background: #eee;
            }
            .section-marker .expand-btn .arrow {
              display: inline-block;
              margin-left: 6px;
              transition: transform 0.2s ease;
            }
            .section-marker .expand-btn.expanded .arrow {
              transform: rotate(180deg);
            }
            /* Collapsible content wrapper */
            .skippable-content {
              overflow: hidden;
              max-height: 0;
              opacity: 0;
              transition: max-height 0.3s ease, opacity 0.3s ease, margin 0.3s ease;
              margin: 0;
            }
            .skippable-content.expanded {
              max-height: 5000px;
              opacity: 1;
              margin: 16px 0;
            }
            .skippable-content-inner {
              padding: 12px 0;
              border-left: 2px solid #e0e0e0;
              padding-left: 16px;
              margin-left: 4px;
            }
            /* Progress bar styles */
            .progress-container {
              position: sticky;
              top: 0;
              left: 0;
              right: 0;
              background: rgba(255, 255, 255, 0.95);
              padding: 12px 16px;
              margin: -16px -16px 16px -16px;
              border-bottom: 1px solid #e0e0e0;
              z-index: 100;
              backdrop-filter: blur(10px);
              -webkit-backdrop-filter: blur(10px);
              display: flex;
              flex-direction: column;
              align-items: stretch;
            }
            .progress-bar {
              display: flex;
              gap: 3px;
              height: 8px;
              border-radius: 4px;
              overflow: hidden;
              background: #f0f0f0;
            }
            .progress-segment {
              flex: 1;
              height: 100%;
              transition: background-color 0.3s ease;
            }
            .progress-segment.read {
              background: #4CAF50;
            }
            .progress-segment.analyzed {
              background: #9E9E9E;
            }
            .progress-segment.unanalyzed {
              background: #E8E8E8;
              opacity: 0.6;
            }
            /* Progress info row */
            .progress-info {
              display: flex;
              justify-content: space-between;
              align-items: center;
              margin-top: 8px;
              font-family: -apple-system, system-ui, sans-serif;
            }
            .read-count {
              font-size: 13px;
              font-weight: 600;
              color: #4CAF50;
            }
            /* Analysis status styles */
            .analysis-status {
              font-size: 12px;
              color: #888;
            }
            .analysis-status.complete {
              color: #4CAF50;
            }
            .analysis-status.scroll-hint {
              color: #666;
            }
            .analysis-status.analyzing {
              color: #F57C00;
              animation: pulse-analyzing 1.5s ease-in-out infinite;
            }
            @keyframes pulse-analyzing {
              0%, 100% { opacity: 1; }
              50% { opacity: 0.5; }
            }
            /* Inline loader spinner */
            .loader {
              display: inline-block;
              width: 12px;
              height: 12px;
              border: 2px solid #F57C00;
              border-top-color: transparent;
              border-radius: 50%;
              animation: spin 0.8s linear infinite;
              vertical-align: middle;
              margin-right: 4px;
            }
            @keyframes spin {
              to { transform: rotate(360deg); }
            }
            /* Checkbox button styles */
            .section-marker .section-footer {
              display: flex;
              justify-content: space-between;
              align-items: center;
              margin-top: 12px;
            }
            .section-marker .check-btn {
              display: flex;
              align-items: center;
              gap: 6px;
              padding: 6px 12px;
              font-size: 12px;
              font-weight: 500;
              color: #888;
              background: rgba(255, 255, 255, 0.8);
              border: 1px solid #ddd;
              border-radius: 16px;
              cursor: pointer;
              transition: all 0.2s ease;
            }
            .section-marker .check-btn:active {
              transform: scale(0.95);
            }
            .section-marker .check-btn.checked {
              background: rgba(76, 175, 80, 0.15);
              border-color: #4CAF50;
              color: #2E7D32;
            }
            .section-marker .check-icon {
              width: 18px;
              height: 18px;
              border: 2px solid #ccc;
              border-radius: 50%;
              display: flex;
              align-items: center;
              justify-content: center;
              transition: all 0.2s ease;
            }
            .section-marker .check-btn.checked .check-icon {
              background: #4CAF50;
              border-color: #4CAF50;
            }
            .section-marker .check-icon::after {
              content: '';
              width: 6px;
              height: 10px;
              border: solid white;
              border-width: 0 2px 2px 0;
              transform: rotate(45deg);
              margin-bottom: 2px;
              opacity: 0;
              transition: opacity 0.2s ease;
            }
            .section-marker .check-btn.checked .check-icon::after {
              opacity: 1;
            }
        """ : ""

        // Scroll detection script for progressive loading
        let scrollDetectionScript = needsMoreContent ? """
            // Progressive loading scroll detection
            var analyzedUpTo = \(analyzedUpToIndex);
            var totalBlocks = \(totalBlocks);
            var loadingMore = false;
            var lastRequestTime = 0;

            console.log('🟢 Scroll detection initialized: analyzedUpTo=' + analyzedUpTo + ', totalBlocks=' + totalBlocks);

            // Update analysis status UI
            function updateAnalysisStatus(status) {
              var statusEl = document.getElementById('analysis-status');
              if (!statusEl) return;

              // Remove all status classes
              statusEl.classList.remove('complete', 'scroll-hint', 'analyzing');

              if (status === 'analyzing') {
                statusEl.innerHTML = '<span class="loader"></span> Analyzing sections...';
                statusEl.classList.add('analyzing');
              } else if (status === 'scroll') {
                statusEl.textContent = 'Scroll to continue';
                statusEl.classList.add('scroll-hint');
              } else if (status === 'complete') {
                statusEl.textContent = 'All sections loaded ✓';
                statusEl.classList.add('complete');
              }
            }

            function checkScrollPosition() {
              if (loadingMore) {
                console.log('🟡 checkScrollPosition: loadingMore=true, skipping');
                return;
              }
              if (analyzedUpTo >= totalBlocks) {
                console.log('🟡 checkScrollPosition: fully analyzed, skipping');
                return;
              }

              var now = Date.now();
              if (now - lastRequestTime < 2000) return; // Debounce: 2 seconds

              var scrollTop = window.scrollY || document.documentElement.scrollTop;
              var scrollHeight = document.documentElement.scrollHeight;
              var clientHeight = window.innerHeight;

              // Trigger when user is 80% down the page
              var scrollPercent = (scrollTop + clientHeight) / scrollHeight;
              console.log('📜 Scroll check: ' + Math.round(scrollPercent * 100) + '% (need 80%)');

              if (scrollPercent > 0.8) {
                loadingMore = true;
                lastRequestTime = now;
                console.log('🟢 Requesting more sections at scroll ' + Math.round(scrollPercent * 100) + '%');

                // Update status to show loading
                updateAnalysisStatus('analyzing');

                if (window.webkit && window.webkit.messageHandlers && window.webkit.messageHandlers.needMoreSections) {
                  console.log('🟢 Sending needMoreSections message to Swift');
                  window.webkit.messageHandlers.needMoreSections.postMessage({});
                } else {
                  console.log('🔴 webkit messageHandlers not available');
                }
                // Reset after a delay to allow another request
                setTimeout(function() { loadingMore = false; console.log('🟡 Reset loadingMore=false'); }, 3000);
              }
            }

            window.addEventListener('scroll', checkScrollPosition);
            console.log('🟢 Added scroll event listener');
            // Also check on load in case page is short
            setTimeout(function() { console.log('🟢 Initial scroll check'); checkScrollPosition(); }, 1000);
        """ : ""

        let mapScript = withMapStyles ? """
            <script>
            function toggleSection(sectionId) {
              var content = document.getElementById('content-' + sectionId);
              var btn = document.getElementById('btn-' + sectionId);
              if (content && btn) {
                content.classList.toggle('expanded');
                btn.classList.toggle('expanded');
                if (btn.classList.contains('expanded')) {
                  btn.innerHTML = 'Hide full section <span class="arrow">▲</span>';
                } else {
                  btn.innerHTML = 'Read full section <span class="arrow">▼</span>';
                }
              }
            }
            function toggleCheck(blockIndex) {
              var btn = document.getElementById('check-' + blockIndex);
              if (btn) {
                var isChecked = btn.classList.toggle('checked');
                updateProgressBar();
                // Notify Swift of the state change
                if (window.webkit && window.webkit.messageHandlers && window.webkit.messageHandlers.sectionRead) {
                  window.webkit.messageHandlers.sectionRead.postMessage({
                    blockIndex: blockIndex,
                    isRead: isChecked
                  });
                }
              }
            }
            function updateProgressBar() {
              var segments = document.querySelectorAll('.progress-segment:not(.unanalyzed)');
              var readCount = 0;
              var total = segments.length;
              segments.forEach(function(seg) {
                var blockIndex = parseInt(seg.getAttribute('data-block'));
                var checkBtn = document.getElementById('check-' + blockIndex);
                if (checkBtn && checkBtn.classList.contains('checked')) {
                  seg.classList.add('read');
                  seg.classList.remove('analyzed');
                  readCount++;
                } else {
                  seg.classList.remove('read');
                  seg.classList.add('analyzed');
                }
              });
              var label = document.getElementById('progress-label');
              if (label) {
                label.textContent = readCount + '/' + total + ' read';
              }
            }
            \(scrollDetectionScript)
            </script>
        """ : ""

        return """
        <!DOCTYPE html>
        <html>
        <head>
          <meta charset="UTF-8">
          <meta name="viewport" content="width=device-width, initial-scale=1">
          <style>
            body {
              font-family: -apple-system, system-ui, Georgia, serif;
              font-size: 18px;
              line-height: 1.6;
              padding: 16px;
              margin: 0;
              color: #000;
              background: #fff;
              overflow-wrap: anywhere;
            }
            img { max-width: 100%; height: auto; }
            svg { max-width: 100%; height: auto; }

            /* Consistent chapter title spacing */
            h1, h2, h3 {
              margin-bottom: 24px;
            }
            /* Hide inconsistent decorative hr elements after titles */
            h1 + hr, h2 + hr, h3 + hr,
            h1 + * + hr, h2 + * + hr, h3 + * + hr {
              display: none;
            }

            /* Figure and caption styling */
            figure,
            .display-image {
              margin: 48px 0 12px 0;
              padding: 0;
              text-align: center;
            }
            figure img,
            .display-image img {
              display: block;
              margin: 0 auto;
            }
            figcaption,
            figure > p:last-child,
            .caption,
            .image-caption,
            .fig-caption,
            .photo-caption,
            .f-caption {
              font-size: 14px;
              font-style: italic;
              color: #666;
              text-align: center;
              margin-top: 10px;
              margin-bottom: 12px;
              line-height: 1.5;
            }
            .f-caption .fig-num {
              font-style: normal;
              font-weight: 600;
              color: #555;
            }
            .f-caption .fig-cap {
              font-style: italic;
            }
            /* Source/copyright info styling */
            .fig-source {
              font-size: 12px;
              font-style: italic;
              color: #888;
              text-align: center;
              margin-top: 4px;
              margin-bottom: 48px;
              line-height: 1.4;
            }
            /* When caption is last (no fig-source), add bottom space */
            .f-caption:last-of-type {
              margin-bottom: 48px;
            }

            /* Footnotes and notes styling */
            aside,
            .footnote,
            .fn,
            .note,
            .endnote,
            [epub\\:type="footnote"],
            [role="doc-footnote"] {
              font-size: 14px;
              font-style: italic;
              color: #666;
              line-height: 1.5;
              margin: 16px 0;
              padding-left: 16px;
              border-left: 2px solid #ddd;
            }

            /* Blockquote styling */
            blockquote {
              font-size: 17px;
              font-style: italic;
              color: #444;
              margin: 24px 16px;
              padding: 12px 20px;
              border-left: 3px solid #ccc;
              background: rgba(0, 0, 0, 0.02);
            }
            blockquote p {
              margin: 0;
            }

            /* Alt text display for images without captions */
            img[alt]:not([alt=""]) {
              /* Alt text is not visible by default, but this ensures proper spacing */
            }
            \(mapStyles)
          </style>
          \(mapScript)
        </head>
        <body>
        \(body)
        </body>
        </html>
        """
    }

    /// Injects section markers into HTML while preserving ALL original content (including images)
    /// Uses position-based insertion instead of rebuilding from extracted blocks
    private func injectSectionMarkers(into html: String, sections: [ChapterSection], readSections: Set<Int>, analyzedUpToIndex: Int = 0, totalBlocks: Int = 0, titlesOnly: Bool = false) -> String {
        // Extract blocks WITH their positions in the original HTML
        let blocks = extractBlocksWithPositions(from: html)

        guard !blocks.isEmpty else {
            return html
        }

        // If no sections yet but we have blocks, still show the progress bar
        if sections.isEmpty {
            let progressBarHTML = buildProgressBar(sections: [], readSections: [], readCount: 0, analyzedUpToIndex: analyzedUpToIndex, totalBlocks: totalBlocks)

            // Insert progress bar at the beginning
            var result = html
            if let bodyStart = result.range(of: "<body", options: .caseInsensitive),
               let bodyTagEnd = result.range(of: ">", range: bodyStart.upperBound..<result.endIndex) {
                result.insert(contentsOf: progressBarHTML, at: bodyTagEnd.upperBound)
            } else {
                result = progressBarHTML + result
            }
            return result
        }

        // Sort sections by block index and filter valid ones
        // Block indices from AI are 1-based, convert to 0-based
        print("🔍 injectSectionMarkers: extracted \(blocks.count) blocks from HTML, have \(sections.count) sections")
        print("🔍 Section block indices: \(sections.map { $0.blockIndex })")

        let sortedSections = sections
            .map { (section: $0, zeroBasedIndex: $0.blockIndex - 1) }
            .filter { item in
                let valid = item.zeroBasedIndex >= 0 && item.zeroBasedIndex < blocks.count
                if !valid {
                    print("⚠️ Filtering out section at block \(item.section.blockIndex) - zeroBasedIndex \(item.zeroBasedIndex) >= blocks.count \(blocks.count)")
                }
                return valid
            }
            .sorted { $0.zeroBasedIndex < $1.zeroBasedIndex }

        print("🔍 After filtering: \(sortedSections.count) sections remain")

        // Remove duplicates (multiple sections pointing to same block)
        var seenIndices = Set<Int>()
        let uniqueSections = sortedSections.filter { item in
            if seenIndices.contains(item.zeroBasedIndex) {
                return false
            }
            seenIndices.insert(item.zeroBasedIndex)
            return true
        }

        guard !uniqueSections.isEmpty else {
            return html
        }

        // Build progress bar HTML
        let readCount = uniqueSections.filter { readSections.contains($0.section.blockIndex) }.count
        let progressBarHTML = buildProgressBar(sections: uniqueSections.map { $0.section }, readSections: readSections, readCount: readCount, analyzedUpToIndex: analyzedUpToIndex, totalBlocks: totalBlocks)

        // Build list of insertions: (position, textToInsert, isClosingTag)
        // We'll process these in reverse order to avoid position shifts
        struct Insertion: Comparable {
            let position: String.Index
            let text: String
            let priority: Int  // Higher priority = insert first at same position

            static func < (lhs: Insertion, rhs: Insertion) -> Bool {
                if lhs.position == rhs.position {
                    return lhs.priority > rhs.priority  // Higher priority first
                }
                return lhs.position > rhs.position  // Later positions first (reverse order)
            }
        }

        var insertions: [Insertion] = []

        for (index, item) in uniqueSections.enumerated() {
            let section = item.section
            let blockIndex = item.zeroBasedIndex
            let block = blocks[blockIndex]
            let sectionId = "section-\(blockIndex)"
            let isRead = readSections.contains(section.blockIndex)

            // Insert marker BEFORE this block
            let markerHTML = buildSectionMarker(section, sectionId: sectionId, isRead: isRead, titlesOnly: titlesOnly)
            insertions.append(Insertion(
                position: block.range.lowerBound,
                text: markerHTML,
                priority: 10  // Markers have high priority
            ))

            // For skippable sections, add wrapper opening tag after the marker
            if section.type == .skippable {
                let openWrapper = "<div id=\"content-\(sectionId)\" class=\"skippable-content\"><div class=\"skippable-content-inner\">"
                insertions.append(Insertion(
                    position: block.range.lowerBound,
                    text: openWrapper,
                    priority: 15  // Higher priority = processed first = ends up AFTER marker
                ))

                // Find where this section ends (before next section, or end of content)
                let closePosition: String.Index
                if index + 1 < uniqueSections.count {
                    // Close before next section's block
                    let nextBlockIndex = uniqueSections[index + 1].zeroBasedIndex
                    closePosition = blocks[nextBlockIndex].range.lowerBound
                } else {
                    // Last section - close after the last block
                    closePosition = blocks.last!.range.upperBound
                }

                let closeWrapper = "</div></div>"
                insertions.append(Insertion(
                    position: closePosition,
                    text: closeWrapper,
                    priority: 5  // Lower priority = processed last = ends up BEFORE next marker
                ))
            }
        }

        // Sort insertions in reverse order (later positions first)
        insertions.sort()

        // Apply insertions to the HTML (working backwards preserves positions)
        var result = html
        for insertion in insertions {
            result.insert(contentsOf: insertion.text, at: insertion.position)
        }

        // Insert progress bar at the beginning of body
        if let bodyStart = result.range(of: "<body", options: .caseInsensitive),
           let bodyTagEnd = result.range(of: ">", range: bodyStart.upperBound..<result.endIndex) {
            result.insert(contentsOf: progressBarHTML, at: bodyTagEnd.upperBound)
        } else {
            // No body tag found, prepend
            result = progressBarHTML + result
        }

        print("📍 Injected \(uniqueSections.count) section markers while preserving all content")
        return result
    }

    /// Builds the progress bar HTML with unified 3-state display
    /// States: light grey (not analyzed), grey (analyzed/unread), green (read)
    private func buildProgressBar(sections: [ChapterSection], readSections: Set<Int>, readCount: Int, analyzedUpToIndex: Int = 0, totalBlocks: Int = 0) -> String {
        var segments = ""

        // Add segments for analyzed sections (grey = unread, green = read)
        for section in sections {
            let isRead = readSections.contains(section.blockIndex)
            let stateClass = isRead ? "read" : "analyzed"
            segments += "<div class=\"progress-segment \(stateClass)\" data-block=\"\(section.blockIndex)\"></div>"
        }

        // Add segment for unanalyzed blocks (light grey)
        let unanalyzedBlocks = max(0, totalBlocks - analyzedUpToIndex)
        if unanalyzedBlocks > 0 && totalBlocks > 0 {
            let unanalyzedPercent = Double(unanalyzedBlocks) / Double(totalBlocks) * 100
            segments += "<div class=\"progress-segment unanalyzed\" style=\"flex: \(unanalyzedPercent);\"></div>"
        }

        // Calculate status
        let isFullyAnalyzed = analyzedUpToIndex >= totalBlocks || totalBlocks == 0
        let isInitialLoad = analyzedUpToIndex == 0 && totalBlocks > 0

        // Estimate remaining sections based on current ratio
        let estimatedRemainingSections: Int
        if analyzedUpToIndex > 0 && sections.count > 0 && unanalyzedBlocks > 0 {
            let sectionsPerBlock = Double(sections.count) / Double(analyzedUpToIndex)
            estimatedRemainingSections = Int(ceil(Double(unanalyzedBlocks) * sectionsPerBlock))
        } else {
            estimatedRemainingSections = 0
        }

        // Status text and class
        let statusText: String
        let statusClass: String
        if isFullyAnalyzed {
            statusText = "All sections loaded ✓"
            statusClass = "complete"
        } else if isInitialLoad {
            statusText = "<span class=\"loader\"></span> Analyzing sections..."
            statusClass = "analyzing"
        } else {
            statusText = "~\(estimatedRemainingSections) more · Scroll to load"
            statusClass = "scroll-hint"
        }

        // Simple read counter
        let readLabel = "\(readCount)/\(sections.count) read"

        return """
        <div class="progress-container">
          <div class="progress-bar">\(segments)</div>
          <div class="progress-info">
            <span id="progress-label" class="read-count">\(readLabel)</span>
            <span id="analysis-status" class="analysis-status \(statusClass)">\(statusText)</span>
          </div>
        </div>
        """
    }

    /// Represents a block element with its position in the original HTML
    struct BlockPosition {
        let content: String
        let range: Range<String.Index>
    }

    /// Extracts block-level elements from HTML (public for use by ReaderView)
    func extractBlocks(from html: String) -> [String] {
        return extractBlocksWithPositions(from: html).map { $0.content }
    }

    /// Extracts block-level elements with their positions in the original HTML
    func extractBlocksWithPositions(from html: String) -> [BlockPosition] {
        // First, try to extract the body content and track offset
        var content = html
        var bodyOffset: String.Index = html.startIndex

        if let bodyStart = html.range(of: "<body", options: .caseInsensitive),
           let bodyTagEnd = html.range(of: ">", range: bodyStart.upperBound..<html.endIndex),
           let bodyEnd = html.range(of: "</body>", options: .caseInsensitive) {
            content = String(html[bodyTagEnd.upperBound..<bodyEnd.lowerBound])
            bodyOffset = bodyTagEnd.upperBound
        }

        var blocks: [BlockPosition] = []

        // STEP 1: Try to extract p, h1-h6, blockquote, li elements WITHOUT div
        // This avoids capturing wrapper divs that contain multiple paragraphs
        let primaryPattern = "<(p|h[1-6]|blockquote|li)[^>]*>([\\s\\S]*?)</\\1>"

        if let regex = try? NSRegularExpression(pattern: primaryPattern, options: [.caseInsensitive]) {
            let nsRange = NSRange(content.startIndex..., in: content)
            let matches = regex.matches(in: content, range: nsRange)

            for match in matches {
                if let rangeInContent = Range(match.range, in: content) {
                    let block = String(content[rangeInContent])
                    // Only include blocks with actual text content
                    let textContent = block.replacingOccurrences(of: "<[^>]+>", with: "", options: .regularExpression)
                    if !textContent.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                        let startDistance = content.distance(from: content.startIndex, to: rangeInContent.lowerBound)
                        let endDistance = content.distance(from: content.startIndex, to: rangeInContent.upperBound)
                        let originalStart = html.index(bodyOffset, offsetBy: startDistance)
                        let originalEnd = html.index(bodyOffset, offsetBy: endDistance)

                        blocks.append(BlockPosition(
                            content: block,
                            range: originalStart..<originalEnd
                        ))
                    }
                }
            }
        }

        print("📦 Primary extraction found \(blocks.count) blocks (p, h1-h6, blockquote, li)")

        // STEP 2: If primary approach found nothing, try including divs but filter out wrapper divs
        if blocks.isEmpty {
            let divPattern = "<div[^>]*>([\\s\\S]*?)</div>"
            if let regex = try? NSRegularExpression(pattern: divPattern, options: [.caseInsensitive]) {
                let nsRange = NSRange(content.startIndex..., in: content)
                let matches = regex.matches(in: content, range: nsRange)

                for match in matches {
                    if let rangeInContent = Range(match.range, in: content) {
                        let block = String(content[rangeInContent])

                        // Skip wrapper divs that contain other block elements
                        let innerContent = block.replacingOccurrences(of: "^<div[^>]*>", with: "", options: .regularExpression)
                            .replacingOccurrences(of: "</div>$", with: "", options: .regularExpression)
                        let containsNestedBlocks = innerContent.range(of: "<(p|div|h[1-6]|blockquote|li)[^>]*>", options: .regularExpression) != nil

                        if containsNestedBlocks {
                            print("📦 Skipping wrapper div (contains nested blocks)")
                            continue
                        }

                        let textContent = block.replacingOccurrences(of: "<[^>]+>", with: "", options: .regularExpression)
                        if !textContent.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                            let startDistance = content.distance(from: content.startIndex, to: rangeInContent.lowerBound)
                            let endDistance = content.distance(from: content.startIndex, to: rangeInContent.upperBound)
                            let originalStart = html.index(bodyOffset, offsetBy: startDistance)
                            let originalEnd = html.index(bodyOffset, offsetBy: endDistance)

                            blocks.append(BlockPosition(
                                content: block,
                                range: originalStart..<originalEnd
                            ))
                        }
                    }
                }
            }
            print("📦 Div extraction found \(blocks.count) blocks (excluding wrapper divs)")
        }

        // STEP 3: If still empty, try simpler paragraph splitting as last resort
        if blocks.isEmpty {
            let parts = content.components(separatedBy: "</p>")
            var currentIndex = content.startIndex
            for part in parts {
                if let startRange = part.range(of: "<p", options: .caseInsensitive) {
                    let block = String(part[startRange.lowerBound...]) + "</p>"
                    let textContent = block.replacingOccurrences(
                        of: "<[^>]+>",
                        with: "",
                        options: .regularExpression
                    )
                    if !textContent.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                        if let blockRange = content.range(of: block, range: currentIndex..<content.endIndex) {
                            let startDistance = content.distance(from: content.startIndex, to: blockRange.lowerBound)
                            let endDistance = content.distance(from: content.startIndex, to: blockRange.upperBound)
                            let originalStart = html.index(bodyOffset, offsetBy: startDistance)
                            let originalEnd = html.index(bodyOffset, offsetBy: endDistance)

                            blocks.append(BlockPosition(
                                content: block,
                                range: originalStart..<originalEnd
                            ))
                            currentIndex = blockRange.upperBound
                        }
                    }
                }
            }
            print("📦 Fallback paragraph splitting found \(blocks.count) blocks")
        }

        print("📦 Total extracted \(blocks.count) blocks with positions from HTML")
        return blocks
    }

    /// Builds the HTML for a section marker
    private func buildSectionMarker(_ section: ChapterSection, sectionId: String, isRead: Bool, titlesOnly: Bool = false) -> String {
        let typeClass = section.type == .essential ? "essential" : "skippable"
        let label = section.type == .essential ? "ESSENTIAL" : "SKIPPABLE"
        let blockIndex = section.blockIndex

        // Build reason text (for skippable sections)
        let reasonText = section.reason != nil ? " · \(section.reason!)" : ""
        let labelWithReason = section.type == .skippable ? "\(label)\(reasonText)" : label

        // Build summary HTML (skip if titlesOnly mode)
        let summaryHTML: String
        if titlesOnly {
            summaryHTML = ""
        } else if let summary = section.summary, !summary.isEmpty {
            summaryHTML = "<p class=\"section-summary\">\(summary)</p>"
        } else {
            summaryHTML = ""
        }

        // Build checkbox button HTML (for all sections)
        let checkedClass = isRead ? " checked" : ""
        let checkboxHTML = """
        <button id="check-\(blockIndex)" class="check-btn\(checkedClass)" onclick="toggleCheck(\(blockIndex))">
          <span class="check-icon"></span>
          <span>Mark read</span>
        </button>
        """

        // Build expand button HTML (only for skippable sections)
        let expandButtonHTML: String
        if section.type == .skippable {
            expandButtonHTML = """
            <button id="btn-\(sectionId)" class="expand-btn" onclick="toggleSection('\(sectionId)')">
              Read full section <span class="arrow">▼</span>
            </button>
            """
        } else {
            expandButtonHTML = ""
        }

        // Footer contains expand button (left) and checkbox (right)
        let footerHTML: String
        if section.type == .skippable {
            footerHTML = """
            <div class="section-footer">
              \(expandButtonHTML)
              \(checkboxHTML)
            </div>
            """
        } else {
            footerHTML = """
            <div class="section-footer">
              <span></span>
              \(checkboxHTML)
            </div>
            """
        }

        return """
        <div class="section-marker \(typeClass)">
          <p class="section-label">\(labelWithReason)</p>
          <p class="section-title">\(section.title)</p>
          \(summaryHTML)
          \(footerHTML)
        </div>
        """
    }

    // MARK: - Chapter Overview Mode

    /// Loads a chapter with a single overview summary card at the top
    func loadChapterWithOverview(_ chapter: Chapter, contentRootURL: URL, bookRootURL: URL, overviewSummary: String) {
        guard let href = chapter.spineItems.first else {
            print("❌ No href in spineItems")
            return
        }

        let (file, anchor) = parseHref(href)
        let fileURL = contentRootURL.appendingPathComponent(file)

        guard FileManager.default.fileExists(atPath: fileURL.path) else {
            print("❌ Missing file on disk for overview mode")
            return
        }

        guard let raw = readTextFile(fileURL) else {
            print("❌ Failed to read XHTML as text")
            return
        }

        let body = extractBody(from: raw) ?? raw

        // SVG pages load raw
        let isSVGPage = body.range(of: "<svg", options: .caseInsensitive) != nil
        if isSVGPage {
            webView.loadFileURL(fileURL, allowingReadAccessTo: bookRootURL)
            return
        }

        // Determine end boundary
        var endAnchor: String? = nil
        if chapter.spineItems.count > 1 {
            let (nextFile, nextAnchor) = parseHref(chapter.spineItems[1])
            if nextFile == file || nextFile.isEmpty {
                endAnchor = nextAnchor
            }
        }

        var sectionHTML: String
        if let anchor {
            sectionHTML = extractFromAnchor(anchor, html: body, endAnchor: endAnchor)
        } else if let endAnchor {
            if let range = body.range(of: "id=\"\(endAnchor)\"", options: .caseInsensitive) ??
               body.range(of: "id='\(endAnchor)'", options: .caseInsensitive) {
                var idx = range.lowerBound
                while idx > body.startIndex {
                    idx = body.index(before: idx)
                    if body[idx] == "<" {
                        sectionHTML = String(body[..<idx])
                        break
                    }
                }
                sectionHTML = body
            } else {
                sectionHTML = body
            }
        } else {
            sectionHTML = body
        }

        // Inject overview card at the top
        let overviewCardHTML = buildOverviewCard(summary: overviewSummary)
        sectionHTML = overviewCardHTML + sectionHTML

        let finalHTML = wrapWithOverviewStyles(sectionHTML)

        let chapterDir = fileURL.deletingLastPathComponent()
        guard let renderedURL = writeRenderedHTML(finalHTML, nextTo: fileURL, in: chapterDir) else {
            print("❌ Failed to write rendered HTML for overview")
            return
        }

        webView.loadFileURL(renderedURL, allowingReadAccessTo: bookRootURL)
    }

    /// Builds the overview card HTML
    private func buildOverviewCard(summary: String) -> String {
        return """
        <div class="overview-card">
          <div class="overview-header">
            <span class="overview-icon">📖</span>
            <span class="overview-label">Chapter Overview</span>
          </div>
          <div class="overview-content">
            \(summary.replacingOccurrences(of: "\n\n", with: "</p><p>").replacingOccurrences(of: "\n", with: "<br>"))
          </div>
        </div>
        """
    }

    /// Wraps HTML with overview-specific styles
    private func wrapWithOverviewStyles(_ body: String) -> String {
        return """
        <!DOCTYPE html>
        <html>
        <head>
          <meta charset="UTF-8">
          <meta name="viewport" content="width=device-width, initial-scale=1">
          <style>
            body {
              font-family: -apple-system, system-ui, Georgia, serif;
              font-size: 18px;
              line-height: 1.6;
              padding: 16px;
              margin: 0;
              color: #000;
              background: #fff;
              overflow-wrap: anywhere;
            }
            img { max-width: 100%; height: auto; }
            svg { max-width: 100%; height: auto; }

            h1, h2, h3 {
              margin-bottom: 24px;
            }
            h1 + hr, h2 + hr, h3 + hr,
            h1 + * + hr, h2 + * + hr, h3 + * + hr {
              display: none;
            }

            figure, .display-image {
              margin: 48px 0 12px 0;
              padding: 0;
              text-align: center;
            }
            figure img, .display-image img {
              display: block;
              margin: 0 auto;
            }
            figcaption, .caption, .image-caption {
              font-size: 14px;
              font-style: italic;
              color: #666;
              text-align: center;
              margin-top: 10px;
              margin-bottom: 12px;
              line-height: 1.5;
            }

            blockquote {
              font-size: 17px;
              font-style: italic;
              color: #444;
              margin: 24px 16px;
              padding: 12px 20px;
              border-left: 3px solid #ccc;
              background: rgba(0, 0, 0, 0.02);
            }

            /* Overview card styles */
            .overview-card {
              margin: 0 -16px 32px -16px;
              padding: 20px 16px;
              background: linear-gradient(135deg, rgba(76, 175, 80, 0.12), rgba(76, 175, 80, 0.06));
              border-bottom: 3px solid #4CAF50;
            }
            .overview-header {
              display: flex;
              align-items: center;
              gap: 8px;
              margin-bottom: 16px;
            }
            .overview-icon {
              font-size: 24px;
            }
            .overview-label {
              font-family: -apple-system, system-ui, sans-serif;
              font-size: 14px;
              font-weight: 600;
              text-transform: uppercase;
              letter-spacing: 0.5px;
              color: #2E7D32;
            }
            .overview-content {
              font-family: -apple-system, system-ui, sans-serif;
              font-size: 17px;
              line-height: 1.7;
              color: #2E4A2F;
            }
            .overview-content p {
              margin: 0 0 12px 0;
            }
            .overview-content p:last-child {
              margin-bottom: 0;
            }
          </style>
        </head>
        <body>
        \(body)
        </body>
        </html>
        """
    }

    // MARK: - Scroll Position Preservation

    private var savedScrollPosition: CGFloat = 0
    private var pendingScrollRestore = false

    /// Saves scroll position, calls reload, then restores position after load
    func saveAndReloadWithSections(reload: @escaping () -> Void) {
        // Get current scroll position
        webView.evaluateJavaScript("window.scrollY || document.documentElement.scrollTop") { [weak self] result, error in
            if let scrollY = result as? CGFloat {
                self?.savedScrollPosition = scrollY
                print("🟢 Saved scroll position: \(scrollY)")
            } else if let scrollY = result as? Double {
                self?.savedScrollPosition = CGFloat(scrollY)
                print("🟢 Saved scroll position: \(scrollY)")
            }
            self?.pendingScrollRestore = true
            reload()
        }
    }

    /// Called after page load to restore scroll position
    private func restoreScrollPositionIfNeeded() {
        guard pendingScrollRestore else { return }
        pendingScrollRestore = false

        let scrollY = savedScrollPosition
        print("🟢 Restoring scroll position to: \(scrollY)")

        // Small delay to ensure page is rendered
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.1) { [weak self] in
            self?.webView.evaluateJavaScript("window.scrollTo(0, \(scrollY))") { _, error in
                if let error = error {
                    print("🔴 Failed to restore scroll: \(error)")
                } else {
                    print("🟢 Scroll position restored")
                }
            }
        }
    }

    // MARK: - Dynamic Section Injection (unused but kept for reference)

    /// Injects new section markers into the existing WebView DOM
    func injectSections(_ sections: [ChapterSection], readSections: Set<Int>, totalSectionCount: Int) {
        guard !sections.isEmpty else { return }

        // Build JavaScript to inject each section marker
        var jsCode = ""

        for section in sections {
            let isRead = readSections.contains(section.blockIndex)
            let markerHTML = buildSectionMarker(section, sectionId: "section-\(section.blockIndex - 1)", isRead: isRead)
                .replacingOccurrences(of: "\\", with: "\\\\")
                .replacingOccurrences(of: "'", with: "\\'")
                .replacingOccurrences(of: "\n", with: "\\n")

            // Find the paragraph at blockIndex and insert the marker before it
            let blockIndex = section.blockIndex - 1  // Convert to 0-based

            jsCode += """
            (function() {
              var blocks = document.querySelectorAll('p, div.calibre3, div.calibre4, div.calibre24, h1, h2, h3, h4, h5, h6, blockquote');
              var targetIndex = \(blockIndex);
              if (targetIndex < blocks.length) {
                var target = blocks[targetIndex];
                var marker = document.createElement('div');
                marker.innerHTML = '\(markerHTML)';
                var markerEl = marker.firstChild;
                if (target.parentNode) {
                  target.parentNode.insertBefore(markerEl, target);
                }

                // For skippable sections, wrap content until next marker
                \(section.type == .skippable ? """
                var contentWrapper = document.createElement('div');
                contentWrapper.id = 'content-section-\(blockIndex)';
                contentWrapper.className = 'skippable-content';
                var innerWrapper = document.createElement('div');
                innerWrapper.className = 'skippable-content-inner';
                contentWrapper.appendChild(innerWrapper);

                // Move elements until next section marker
                var sibling = markerEl.nextSibling;
                while (sibling && !sibling.classList?.contains('section-marker')) {
                  var next = sibling.nextSibling;
                  innerWrapper.appendChild(sibling);
                  sibling = next;
                  // Limit to prevent infinite loop
                  if (innerWrapper.children.length > 50) break;
                }
                markerEl.parentNode.insertBefore(contentWrapper, markerEl.nextSibling);
                """ : "")
              }
            })();
            """
        }

        // Add new progress bar segments
        jsCode += """
        (function() {
          var progressBar = document.querySelector('.progress-bar');
          if (progressBar) {
            \(sections.map { section in
                let isRead = readSections.contains(section.blockIndex)
                let readClass = isRead ? "read" : "unread"
                return "progressBar.innerHTML += '<div class=\"progress-segment \(readClass)\" data-block=\"\(section.blockIndex)\"></div>';"
            }.joined(separator: "\n"))

            // Update the progress label
            var label = document.getElementById('progress-label');
            if (label) {
              var total = document.querySelectorAll('.progress-segment').length;
              var readCount = document.querySelectorAll('.progress-segment.read').length;
              label.textContent = readCount + ' of ' + total + ' sections read';
            }
          }

          // Update scroll detection variables
          analyzedUpTo = \(sections.last?.blockIndex ?? 0);
        })();
        """

        webView.evaluateJavaScript(jsCode) { result, error in
            if let error = error {
                print("❌ Failed to inject sections: \(error)")
            } else {
                print("✅ Dynamically injected \(sections.count) new sections")
            }
        }
    }

    // MARK: - WKNavigationDelegate

    func webView(_ webView: WKWebView, didFinish navigation: WKNavigation!) {
        print("✅ WKWebView finished loading:", webView.url?.absoluteString ?? "(no url)")
        restoreScrollPositionIfNeeded()
    }
}
