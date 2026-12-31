import Foundation

/// Makes diagnostic text fit to be pasted where anybody can read it.
public enum PublicText {
    /// Takes out what identifies one person's equipment and is no use in a bug report: serial
    /// numbers, on their own and inside a display's key, and the home folder's name.
    public static func scrub(_ text: String, serials: [UInt32], home: String) -> String {
        var text = text
        if home.count > 1 { text = text.replacingOccurrences(of: home, with: "~") }
        // vendor-model-serial. Covers displays that are only in the log and not attached now.
        text = text.replacingOccurrences(of: #"\b(\d+-\d+)-\d{3,}"#, with: "$1-…", options: .regularExpression)
        // Longest first, so a short one cannot cut a longer one in half. A one- or two-digit
        // serial is a placeholder, and taking it out would eat ordinary numbers.
        for serial in Set(serials).sorted(by: >) where serial > 99 {
            text = text.replacingOccurrences(of: "\\b\(serial)\\b", with: "…", options: .regularExpression)
        }
        return text
    }
}
