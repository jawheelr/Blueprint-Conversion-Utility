import SwiftUI
import UniformTypeIdentifiers

/// What is carried while a list item is dragged: where it came from in the blueprint.
struct ItemDrag: Codable, Transferable {
    let steps: [String]

    init(path: [JSONPathStep]) {
        steps = path.map { step in
            switch step {
            case .key(let key): return "k:" + key
            case .index(let index): return "i:\(index)"
            }
        }
    }

    var path: [JSONPathStep] {
        steps.compactMap { text in
            if text.hasPrefix("k:") { return .key(String(text.dropFirst(2))) }
            if text.hasPrefix("i:"), let index = Int(text.dropFirst(2)) { return .index(index) }
            return nil
        }
    }

    static var transferRepresentation: some TransferRepresentation {
        CodableRepresentation(contentType: .json)
    }
}
