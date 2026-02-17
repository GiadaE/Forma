//
//  UTType+EPUB.swift
//  AIReader
//
//  Created by Giada Lanzalaco on 3/1/26.
//

import UniformTypeIdentifiers

extension UTType {
    static var epub: UTType {
        UTType(filenameExtension: "epub") ?? UTType.data
    }
}
