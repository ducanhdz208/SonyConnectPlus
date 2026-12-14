import AppKit
import SonyKit

/// Which colour of the headphones to draw. Each finish is an asset named after the model plus a suffix
/// ("wh-1000xm5-silver"); the plain asset is the colour its render was made in, black for most models.
enum ProductFinish: String, CaseIterable, Identifiable {
    case standard, silver, blue, pink

    var id: String { rawValue }

    var name: String {
        switch self {
        case .standard: "Black"
        case .silver: "Silver"
        case .blue: "Blue"
        case .pink: "Pink"
        }
    }

    func assetName(model: String) -> String {
        model.lowercased().replacingOccurrences(of: " ", with: "-") + (self == .standard ? "" : "-\(rawValue)")
    }

    /// The image for a colour the headset reported. White and cream models use the silver image.
    init?(_ color: ModelColor) {
        switch color.family {
        case .black: self = .standard
        case .white, .silver, .cream, .gray: self = .silver
        case .blue: self = .blue
        case .pink: self = .pink
        default: return nil
        }
    }

    /// The finishes there's an image for.
    static func available(for model: String) -> [ProductFinish] {
        allCases.filter { NSImage(named: $0.assetName(model: model)) != nil }
    }
}
