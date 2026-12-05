//
// MetamodelNamespaceScan.swift
// ECore
//
//  Copyright © 2026 Rene Hexel. All rights reserved.
//
import EMFBase
import Foundation
import SwiftXML

/// Finds the namespace URIs of the root packages of a metamodel document without loading it.
///
/// Nothing is resolved, and no other document is read. An Ecore document in XMI holds its root
/// packages as its root element or as the children of an `xmi:XMI` element; a metamodel in
/// JSON holds them as its root object or as the objects of its root array.
///
/// An XMI document is scanned at the level of its tags, without building a tree: where the
/// root element is the package, only the start of the document up to the end of its start tag
/// is read; where it is an `xmi:XMI` element, the start tags of its children are read and the
/// content of each child is skipped. Only a document in an encoding other than UTF-8 or ASCII,
/// or whose namespace URI is not ASCII, is parsed completely instead. Documents in other
/// formats, such as KM3, Emfatic, Xcore, OCLinEcore or the grammar formats, have no namespace
/// URIs that the scan finds.
enum MetamodelNamespaceScan {
    /// The local name of the element of an Ecore package.
    static let packageElement = EcoreClassifier.ePackage.rawValue

    /// The name of the attribute or member that holds the namespace URI of a package.
    static let namespaceAttribute = EcoreFeatureName.nsURI.rawValue

    /// The namespace URIs of the root packages of a document.
    ///
    /// - Parameter data: The bytes of the document.
    /// - Returns: The non-empty namespace URIs in document order, or none if the document is
    ///   neither an Ecore document nor a metamodel in JSON, or cannot be read.
    static func rootNamespaceURIs(in data: Data) -> [String] {
        if ModelFormat.detect(data: data) == .json { return jsonNamespaceURIs(in: data) }
        var scanner = TagScanner(data)
        if let scanned = scanner.rootNamespaceURIs() { return scanned }
        return parsedNamespaceURIs(in: data)
    }

    /// The namespace URIs of the root packages of an XMI document, read from its parsed tree.
    ///
    /// - Parameter data: The bytes of the document.
    /// - Returns: The non-empty namespace URIs in document order, or none if the document
    ///   cannot be parsed.
    static func parsedNamespaceURIs(in data: Data) -> [String] {
        guard let text = try? DecodedText(decodingXML: data).text,
            let document = try? parseXML(fromText: text, keepComments: false)
        else { return [] }
        var packages: [XElement] = []
        for element in document.children {
            if localName(of: element.name) == XMIDocumentSyntax.multipleRootElement {
                packages += element.children.filter { localName(of: $0.name) == packageElement }
            } else if localName(of: element.name) == packageElement {
                packages.append(element)
            }
        }
        return packages.compactMap { $0[namespaceAttribute] }.filter { !$0.isEmpty }
    }

    /// The namespace URIs of the root packages of a metamodel in JSON.
    ///
    /// - Parameter data: The bytes of the document.
    /// - Returns: The non-empty namespace URIs of the root objects, in document order.
    private static func jsonNamespaceURIs(in data: Data) -> [String] {
        guard let value = try? JSONSerialization.jsonObject(with: data) else { return [] }
        let roots = (value as? [Any]) ?? [value]
        return roots.compactMap { ($0 as? [String: Any])?[namespaceAttribute] as? String }.filter { !$0.isEmpty }
    }

    /// The name of an element without its namespace prefix.
    ///
    /// - Parameter name: The qualified name of the element.
    /// - Returns: The text after the last colon of the name, or the whole name.
    static func localName<Name: StringProtocol>(of name: Name) -> Substring {
        let whole = Substring(name)
        return whole.split(separator: CrossReferenceSyntax.qualifierSeparator).last ?? whole
    }
}

/// Reads the tags of an XMI document from its bytes, without building a tree.
///
/// The scanner understands what can stand between tags in a well-formed document: the XML
/// declaration and processing instructions, comments, a document type declaration, character
/// data sections, character data, and attribute values in either kind of quotation mark, which
/// may contain `>`. It gives up, so that the caller parses the document instead, wherever it
/// cannot decide, such as for a document that is not in UTF-8 or ASCII.
struct TagScanner {
    /// The bytes of the document.
    private let bytes: [UInt8]

    /// The position of the next byte to read.
    private var position = 0

    /// Creates a scanner of a document.
    ///
    /// - Parameter data: The bytes of the document.
    init(_ data: Data) {
        bytes = [UInt8](data)
    }

    /// The byte values that the scanner recognises.
    private enum Byte {
        static let less = UInt8(ascii: "<")
        static let greater = UInt8(ascii: ">")
        static let slash = UInt8(ascii: "/")
        static let question = UInt8(ascii: "?")
        static let exclamation = UInt8(ascii: "!")
        static let equals = UInt8(ascii: "=")
        static let doubleQuote = UInt8(ascii: "\"")
        static let singleQuote = UInt8(ascii: "'")
        static let ampersand = UInt8(ascii: "&")
        static let byteOrderMark: [UInt8] = [0xEF, 0xBB, 0xBF]
        static let commentStart = Array("<!--".utf8)
        static let commentEnd = Array("-->".utf8)
        static let characterDataStart = Array("<![CDATA[".utf8)
        static let characterDataEnd = Array("]]>".utf8)
        static let processingInstructionEnd = Array("?>".utf8)
    }

    /// The encodings, in lowercase, in which the bytes of the markup are those of ASCII.
    private static let asciiCompatibleEncodings: Set<String> = ["utf-8", "utf8", "us-ascii", "ascii"]

    /// The name of the attribute of the XML declaration that names the encoding.
    private static let encodingAttribute = "encoding"

    /// A start tag of an element.
    private struct StartTag {
        /// The qualified name of the element.
        let name: String

        /// The attributes of the element, by qualified name.
        let attributes: [String: String]

        /// Whether the tag ends the element as well (`<name/>`).
        let isEmpty: Bool
    }

    /// The namespace URIs of the root packages of the document.
    ///
    /// - Returns: The non-empty namespace URIs in document order, none if the root element is
    ///   neither a package nor an `xmi:XMI` element, or `nil` if the scanner cannot decide.
    mutating func rootNamespaceURIs() -> [String]? {
        if bytes.starts(with: Byte.byteOrderMark) { position = Byte.byteOrderMark.count }
        guard let first = bytes.dropFirst(position).first(where: { !isSpace($0) }), first == Byte.less else {
            return bytes.dropFirst(position).allSatisfy(isSpace) ? [] : nil
        }
        guard let root = nextRootStartTag() else { return nil }
        let rootName = MetamodelNamespaceScan.localName(of: root.name)
        if rootName == MetamodelNamespaceScan.packageElement {
            return namespace(of: root).map { $0.map { [$0] } ?? [] }
        }
        guard rootName == XMIDocumentSyntax.multipleRootElement else { return [] }
        guard !root.isEmpty else { return [] }
        var namespaces: [String] = []
        while let child = nextChildStartTag() {
            guard MetamodelNamespaceScan.localName(of: child.name) == MetamodelNamespaceScan.packageElement else {
                continue
            }
            guard let namespace = namespace(of: child) else { return nil }
            if let namespace { namespaces.append(namespace) }
        }
        return failed ? nil : namespaces
    }

    /// Whether the scanner met something that it cannot read.
    private var failed = false

    /// The namespace URI of a package tag.
    ///
    /// - Parameter tag: The start tag of the package.
    /// - Returns: The namespace URI, `.some(nil)` if the package has none, or `nil` if it is
    ///   not ASCII and must be decoded by the parser.
    private func namespace(of tag: StartTag) -> String?? {
        guard let value = tag.attributes[MetamodelNamespaceScan.namespaceAttribute] else { return .some(nil) }
        guard value.utf8.allSatisfy({ $0 < 0x80 }) else { return nil }
        return .some(value.isEmpty ? nil : value)
    }

    /// Reads up to the start tag of the root element.
    ///
    /// - Returns: The start tag, or `nil` if the document has none that the scanner can read,
    ///   or declares an encoding whose markup is not ASCII.
    private mutating func nextRootStartTag() -> StartTag? {
        var checked = false
        while position < bytes.count {
            guard let less = bytes[position...].firstIndex(of: Byte.less) else { return nil }
            position = less
            if starts(with: Byte.commentStart) {
                guard skip(past: Byte.commentEnd) else { return nil }
            } else if starts(with: [Byte.less, Byte.question]) {
                let start = position
                guard skip(past: Byte.processingInstructionEnd) else { return nil }
                if !checked {
                    checked = true
                    guard declaresASCIICompatibleEncoding(bytes[start..<position]) else { return nil }
                }
            } else if starts(with: [Byte.less, Byte.exclamation]) {
                guard skipDeclaration() else { return nil }
            } else {
                return readStartTag()
            }
        }
        return nil
    }

    /// The depth of the element whose content the scanner reads, where the content of the
    /// root element is at depth 1.
    private var depth = 1

    /// Reads up to the start tag of the next child of the root element, skipping the content
    /// of earlier children.
    ///
    /// - Returns: The start tag, or `nil` at the end of the root element or where the scanner
    ///   cannot read on (see ``failed``).
    private mutating func nextChildStartTag() -> StartTag? {
        while position < bytes.count {
            guard let less = bytes[position...].firstIndex(of: Byte.less) else { return fail() }
            position = less
            if starts(with: Byte.commentStart) {
                guard skip(past: Byte.commentEnd) else { return fail() }
            } else if starts(with: Byte.characterDataStart) {
                guard skip(past: Byte.characterDataEnd) else { return fail() }
            } else if starts(with: [Byte.less, Byte.question]) {
                guard skip(past: Byte.processingInstructionEnd) else { return fail() }
            } else if starts(with: [Byte.less, Byte.exclamation]) {
                guard skipDeclaration() else { return fail() }
            } else if starts(with: [Byte.less, Byte.slash]) {
                guard let greater = bytes[position...].firstIndex(of: Byte.greater) else { return fail() }
                position = greater + 1
                depth -= 1
                if depth == 0 { return nil }
            } else {
                guard let tag = readStartTag() else { return fail() }
                let isChild = depth == 1
                if !tag.isEmpty { depth += 1 }
                if isChild { return tag }
            }
        }
        return fail()
    }

    /// Records that the scanner cannot read on.
    ///
    /// - Returns: `nil`, for the caller to return.
    private mutating func fail() -> StartTag? {
        failed = true
        return nil
    }

    /// Reads a start tag at the current position, which holds `<`.
    ///
    /// - Returns: The tag, or `nil` if it does not end or is not well formed.
    private mutating func readStartTag() -> StartTag? {
        var index = position + 1
        let nameStart = index
        while index < bytes.count, !isSpace(bytes[index]), bytes[index] != Byte.slash, bytes[index] != Byte.greater {
            index += 1
        }
        guard index > nameStart, let name = String(bytes: bytes[nameStart..<index], encoding: .utf8) else { return nil }
        var attributes: [String: String] = [:]
        while index < bytes.count {
            while index < bytes.count, isSpace(bytes[index]) { index += 1 }
            guard index < bytes.count else { return nil }
            if bytes[index] == Byte.greater {
                position = index + 1
                return StartTag(name: name, attributes: attributes, isEmpty: false)
            }
            if bytes[index] == Byte.slash {
                guard index + 1 < bytes.count, bytes[index + 1] == Byte.greater else { return nil }
                position = index + 2
                return StartTag(name: name, attributes: attributes, isEmpty: true)
            }
            let attributeStart = index
            while index < bytes.count, !isSpace(bytes[index]), bytes[index] != Byte.equals { index += 1 }
            guard let attribute = String(bytes: bytes[attributeStart..<index], encoding: .utf8) else { return nil }
            while index < bytes.count, isSpace(bytes[index]) { index += 1 }
            guard index < bytes.count, bytes[index] == Byte.equals else { return nil }
            index += 1
            while index < bytes.count, isSpace(bytes[index]) { index += 1 }
            guard index < bytes.count, bytes[index] == Byte.doubleQuote || bytes[index] == Byte.singleQuote else {
                return nil
            }
            let quote = bytes[index]
            let valueStart = index + 1
            guard let valueEnd = bytes[valueStart...].firstIndex(of: quote),
                let value = String(bytes: bytes[valueStart..<valueEnd], encoding: .utf8)
            else { return nil }
            attributes[attribute] = Self.decodingReferences(in: value)
            index = valueEnd + 1
        }
        return nil
    }

    /// The text of an attribute value with its entity and character references replaced.
    ///
    /// - Parameter value: The value as it is written.
    /// - Returns: The value with the predefined entities and numeric character references
    ///   replaced by their characters.
    static func decodingReferences(in value: String) -> String {
        guard value.utf8.contains(Byte.ampersand) else { return value }
        var result = ""
        var remainder = value[...]
        while let ampersand = remainder.firstIndex(of: "&") {
            result += remainder[..<ampersand]
            guard let semicolon = remainder[ampersand...].firstIndex(of: ";") else { break }
            let name = remainder[remainder.index(after: ampersand)..<semicolon]
            if let replacement = Self.character(forReference: name) {
                result.append(replacement)
            } else {
                result += remainder[ampersand...semicolon]
            }
            remainder = remainder[remainder.index(after: semicolon)...]
        }
        return result + remainder
    }

    /// The characters of the entities that XML predefines, by name.
    private static let predefinedEntities: [Substring: Character] = [
        "amp": "&", "lt": "<", "gt": ">", "quot": "\"", "apos": "'",
    ]

    /// The character that an entity or character reference stands for.
    ///
    /// - Parameter name: The text between `&` and `;`.
    /// - Returns: The character, or `nil` if the reference is not one that the scanner knows.
    private static func character(forReference name: Substring) -> Character? {
        if let predefined = predefinedEntities[name] { return predefined }
        guard name.first == "#" else { return nil }
        let digits = name.dropFirst()
        let value = digits.first == "x" ? UInt32(digits.dropFirst(), radix: 16) : UInt32(digits)
        return value.flatMap(Unicode.Scalar.init).map(Character.init)
    }

    /// Whether the bytes of an XML declaration name an encoding whose markup is ASCII.
    ///
    /// - Parameter declaration: The bytes of the processing instruction.
    /// - Returns: `true` if the declaration names no encoding or UTF-8 or ASCII.
    private func declaresASCIICompatibleEncoding(_ declaration: ArraySlice<UInt8>) -> Bool {
        guard let text = String(bytes: declaration, encoding: .utf8),
            let attribute = text.range(of: Self.encodingAttribute)
        else { return true }
        let rest = text[attribute.upperBound...].drop { $0 == " " || $0 == "=" }
        guard let quote = rest.first, quote == "\"" || quote == "'" else { return true }
        let name = rest.dropFirst().prefix { $0 != quote }
        return Self.asciiCompatibleEncodings.contains(name.lowercased())
    }

    /// Moves past the next occurrence of a sequence of bytes.
    ///
    /// - Parameter terminator: The bytes that end what is skipped.
    /// - Returns: `false` if the sequence does not occur.
    private mutating func skip(past terminator: [UInt8]) -> Bool {
        var index = position
        while let candidate = bytes[index...].firstIndex(of: terminator[0]) {
            if bytes[candidate...].starts(with: terminator) {
                position = candidate + terminator.count
                return true
            }
            index = candidate + 1
        }
        return false
    }

    /// Moves past a declaration such as `<!DOCTYPE ...>`, including an internal subset.
    ///
    /// - Returns: `false` if the declaration does not end.
    private mutating func skipDeclaration() -> Bool {
        var nesting = 0
        var index = position + 2
        var quote: UInt8?
        while index < bytes.count {
            let byte = bytes[index]
            if let open = quote {
                if byte == open { quote = nil }
            } else if byte == Byte.doubleQuote || byte == Byte.singleQuote {
                quote = byte
            } else if byte == UInt8(ascii: "[") {
                nesting += 1
            } else if byte == UInt8(ascii: "]") {
                nesting -= 1
            } else if byte == Byte.greater, nesting <= 0 {
                position = index + 1
                return true
            }
            index += 1
        }
        return false
    }

    /// Whether the bytes at the current position start with a sequence.
    ///
    /// - Parameter prefix: The sequence.
    /// - Returns: `true` if they do.
    private func starts(with prefix: [UInt8]) -> Bool {
        bytes[position...].starts(with: prefix)
    }

    /// Whether a byte is white space in XML.
    ///
    /// - Parameter byte: The byte.
    /// - Returns: `true` for space, tab, carriage return and line feed.
    private func isSpace(_ byte: UInt8) -> Bool {
        byte == 0x20 || byte == 0x09 || byte == 0x0A || byte == 0x0D
    }
}
