import Foundation

// Foundation's XML document tree is macOS-only. Build the small subset used by
// DocumentLoader from libxml2, with the tree detached from the parser lifetime.
class XMLNode {
    enum Kind { case element, text, attribute }

    struct Options: OptionSet {
        let rawValue: Int
        static let nodeLoadExternalEntitiesNever = Self(rawValue: 1)
        static let documentTidyHTML = Self(rawValue: 2)
    }

    let kind: Kind
    let name: String?
    let value: String?
    weak var parent: XMLNode?
    var children: [XMLNode]?
    var localName: String? { name?.split(separator: ":").last.map(String.init) }
    var stringValue: String? { value ?? children?.compactMap(\.stringValue).joined() }

    init(_ kind: Kind, name: String? = nil, value: String? = nil) {
        self.kind = kind
        self.name = name
        self.value = value
    }
}

final class XMLElement: XMLNode {
    var attributes: [XMLNode]?
    var uri: String?

    func attribute(forName name: String) -> XMLNode? {
        attributes?.first { $0.name == name }
    }
}

struct XMLDocument {
    private let root: XMLElement
    let dtd: Bool?
    private enum ParseError: Error { case invalidMarkup }

    init(data: Data, options: XMLNode.Options) throws {
        guard let byteCount = Int32(exactly: data.count) else { throw ParseError.invalidMarkup }
        let document = data.withUnsafeBytes { bytes in
            xmlReadMemory(bytes.baseAddress?.assumingMemoryBound(to: CChar.self), byteCount, nil, nil,
                          Int32(XML_PARSE_NONET.rawValue | XML_PARSE_NOERROR.rawValue | XML_PARSE_NOWARNING.rawValue))
        }
        try self.init(document, allowDTD: false)
    }

    init(xmlString: String, options: XMLNode.Options) throws {
        guard let byteCount = Int32(exactly: xmlString.utf8.count) else { throw ParseError.invalidMarkup }
        let document = xmlString.withCString { bytes in
            if options.contains(.documentTidyHTML) {
                return htmlReadMemory(bytes, byteCount, nil, "UTF-8",
                                      Int32(HTML_PARSE_NONET.rawValue | HTML_PARSE_NOERROR.rawValue | HTML_PARSE_NOWARNING.rawValue))
            }
            return xmlReadMemory(bytes, byteCount, nil, "UTF-8",
                                 Int32(XML_PARSE_NONET.rawValue | XML_PARSE_NOERROR.rawValue | XML_PARSE_NOWARNING.rawValue))
        }
        try self.init(document, allowDTD: options.contains(.documentTidyHTML))
    }

    private init(_ document: xmlDocPtr?, allowDTD: Bool) throws {
        guard let document else { throw ParseError.invalidMarkup }
        defer { xmlFreeDoc(document) }
        guard allowDTD || xmlGetIntSubset(document) == nil,
              let element = xmlDocGetRootElement(document),
              let root = Self.copy(element) as? XMLElement else { throw ParseError.invalidMarkup }
        self.root = root
        self.dtd = xmlGetIntSubset(document) == nil ? nil : true
    }

    func rootElement() -> XMLElement? { root }

    private static func copy(_ node: xmlNodePtr) -> XMLNode? {
        switch node.pointee.type {
        case XML_ELEMENT_NODE:
            let element = XMLElement(.element, name: node.pointee.name.map { String(cString: $0) })
            if let uri = node.pointee.ns?.pointee.href { element.uri = String(cString: uri) }
            var attributes: [XMLNode] = []
            var attribute = node.pointee.properties
            while let property = attribute {
                let value = xmlNodeListGetString(node.pointee.doc, property.pointee.children, 1)
                let prefix = property.pointee.ns?.pointee.prefix.map { String(cString: $0) }
                let localName = property.pointee.name.map { String(cString: $0) }
                let name = localName.map { local in prefix.map { $0 + ":" + local } ?? local }
                attributes.append(XMLNode(.attribute, name: name,
                                          value: value.map { String(cString: $0) } ?? ""))
                if let value { xmlFree(value) }
                attribute = property.pointee.next
            }
            element.attributes = attributes
            var children: [XMLNode] = []
            var child = node.pointee.children
            while let current = child {
                if let copied = copy(current) {
                    copied.parent = element
                    children.append(copied)
                }
                child = current.pointee.next
            }
            element.children = children
            return element
        case XML_TEXT_NODE, XML_CDATA_SECTION_NODE:
            return XMLNode(.text, value: node.pointee.content.map { String(cString: $0) })
        default:
            return nil
        }
    }
}
