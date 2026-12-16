import Foundation

/// Terminal ANSI styling utilities.
public enum ANSIColor: String, Sendable {
    case reset = "\u{001B}[0m"
    case bold = "\u{001B}[1m"
    case dim = "\u{001B}[2m"
    case red = "\u{001B}[31m"
    case green = "\u{001B}[32m"
    case yellow = "\u{001B}[33m"
    case blue = "\u{001B}[34m"
    case magenta = "\u{001B}[35m"
    case cyan = "\u{001B}[36m"
    case gray = "\u{001B}[90m"

    public func wrap(_ text: String, enabled: Bool) -> String {
        guard enabled else { return text }
        return "\(self.rawValue)\(text)\(ANSIColor.reset.rawValue)"
    }
}
