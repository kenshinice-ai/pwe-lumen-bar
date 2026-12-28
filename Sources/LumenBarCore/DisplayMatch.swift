import CoreGraphics

/// Which online display a remembered one is.
///
/// The ID and the identity together are certain. After a reconfiguration the ID may be new, and
/// then the identity alone is enough only while no other display shares it. Never a guess: acting
/// on the wrong one of two identical monitors switches off the screen somebody is reading.
public enum DisplayMatch<Display> {
    case found(Display)
    case gone
    case ambiguous

    static func find(id: CGDirectDisplayID, key: String, among online: [Display],
                     id idOf: (Display) -> CGDirectDisplayID,
                     key keyOf: (Display) -> String) -> DisplayMatch {
        let same = online.filter { keyOf($0) == key }
        if let exact = same.first(where: { idOf($0) == id }) { return .found(exact) }
        if same.count > 1 { return .ambiguous }
        return same.first.map(DisplayMatch.found) ?? .gone
    }
}
