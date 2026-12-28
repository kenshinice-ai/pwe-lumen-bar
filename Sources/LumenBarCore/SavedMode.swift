import Foundation

extension DisplayMode {
    /// What the mode is, as opposed to its number in this system's table:
    /// "2560x1440/5120x2880@60".
    public var signature: String {
        "\(width)x\(height)/\(pixelWidth)x\(pixelHeight)@\(Int(refreshRate.rounded()))"
    }
}

/// A resolution as it is written to settings and presets.
///
/// The number alone is a position in a table that another cable, a macOS update or a HiDPI
/// override can reorder, and the same number then means another resolution. So the size and rate
/// decide, and the number only chooses between modes that are the same in both.
public enum SavedMode {
    /// The mode a saved one means now. Nil when the display does not offer it any more, and then
    /// nothing is switched: a near miss is a resolution nobody chose.
    public static func find(id: String?, signature: String?, in modes: [DisplayMode]) -> DisplayMode? {
        guard let signature else {
            // Written before signatures existed. The number is all there is.
            return id.flatMap { id in modes.first { $0.id == id } }
        }
        let same = modes.filter { $0.signature == signature }
        return same.first { $0.id == id } ?? same.first(where: \.usableForDesktop) ?? same.first
    }

    /// Whether `mode` is what was saved.
    public static func matches(_ mode: DisplayMode?, id: String?, signature: String?) -> Bool {
        guard let mode else { return false }
        return signature.map { $0 == mode.signature } ?? (mode.id == id)
    }
}
