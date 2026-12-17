import Foundation

extension AlignmentSpec {
    /// Geometry records the external display's edge. Presets describe the Mac.
    public var macPosition: RelativeEdge { edge.opposite }
}

public struct LayoutMemory {
    public static let slots: [RelativeEdge] = [.left, .bottom, .right]
    private let defaults: UserDefaults
    private let key: String
    public private(set) var layouts: [RelativeEdge: AlignmentSpec] = [:]

    public init(pair: String, defaults: UserDefaults = .standard) {
        self.defaults = defaults
        key = "layouts.v2." + pair
        if let data = defaults.data(forKey: key),
           let saved = try? JSONDecoder().decode([AlignmentSpec].self, from: data) {
            for spec in saved where Self.slots.contains(spec.macPosition) {
                layouts[spec.macPosition] = spec
            }
        }
    }

    public mutating func save(_ spec: AlignmentSpec) throws {
        guard Self.slots.contains(spec.macPosition) else { return }
        var updated = layouts
        updated[spec.macPosition] = spec
        defaults.set(try JSONEncoder().encode(Array(updated.values)), forKey: key)
        layouts = updated
    }
}
