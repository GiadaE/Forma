//
//  XMLParserHelper.swift
//  AIReader
//
//  Created by Giada Lanzalaco on 3/1/26.
//

import Foundation

// MARK: - Simple XML Element

class XMLElement {
    let name: String
    var attributes: [String: String] = [:]
    var children: [XMLElement] = []
    var text: String = ""
    weak var parent: XMLElement?

    init(name: String) {
        self.name = name
    }

    func findFirst(_ elementName: String) -> XMLElement? {
        if name == elementName {
            return self
        }
        for child in children {
            if let found = child.findFirst(elementName) {
                return found
            }
        }
        return nil
    }

    func findAll(_ elementName: String) -> [XMLElement] {
        var results: [XMLElement] = []
        if name == elementName {
            results.append(self)
        }
        for child in children {
            results.append(contentsOf: child.findAll(elementName))
        }
        return results
    }

    func attribute(_ name: String) -> String? {
        attributes[name]
    }

    var textContent: String {
        var content = text
        for child in children {
            content += child.textContent
        }
        return content.trimmingCharacters(in: .whitespacesAndNewlines)
    }
}

// MARK: - XML Parser Delegate

class SimpleXMLParser: NSObject, XMLParserDelegate {
    private var root: XMLElement?
    private var currentElement: XMLElement?
    private var parseError: Error?

    func parse(data: Data) throws -> XMLElement {
        let parser = XMLParser(data: data)
        parser.delegate = self
        parser.shouldProcessNamespaces = false
        parser.shouldReportNamespacePrefixes = false

        if parser.parse(), let root = root {
            return root
        } else if let error = parseError {
            throw error
        } else if let error = parser.parserError {
            throw error
        } else {
            throw NSError(domain: "XMLParser", code: -1, userInfo: [NSLocalizedDescriptionKey: "Unknown parsing error"])
        }
    }

    func parse(string: String) throws -> XMLElement {
        guard let data = string.data(using: .utf8) else {
            throw NSError(domain: "XMLParser", code: -1, userInfo: [NSLocalizedDescriptionKey: "Cannot convert string to data"])
        }
        return try parse(data: data)
    }

    // MARK: - XMLParserDelegate

    func parserDidStartDocument(_ parser: XMLParser) {
        root = nil
        currentElement = nil
    }

    func parser(_ parser: XMLParser, didStartElement elementName: String, namespaceURI: String?, qualifiedName qName: String?, attributes attributeDict: [String: String] = [:]) {
        let element = XMLElement(name: elementName)
        element.attributes = attributeDict

        if root == nil {
            root = element
        }

        element.parent = currentElement
        currentElement?.children.append(element)
        currentElement = element
    }

    func parser(_ parser: XMLParser, foundCharacters string: String) {
        currentElement?.text += string
    }

    func parser(_ parser: XMLParser, didEndElement elementName: String, namespaceURI: String?, qualifiedName qName: String?) {
        currentElement = currentElement?.parent
    }

    func parser(_ parser: XMLParser, parseErrorOccurred parseError: Error) {
        self.parseError = parseError
    }
}
