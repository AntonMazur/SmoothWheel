import AppKit

/// Format the text of a release locally. Images and links stay on GitHub.
enum ReleaseNotes {
    static func formatted(_ source: String) -> NSAttributedString {
        let result = NSMutableAttributedString()
        let body = NSFont.systemFont(ofSize: DesignTokens.Font.body)
        let emphasis = NSFont.systemFont(ofSize: DesignTokens.Font.body, weight: .semibold)
        for line in source.split(whereSeparator: \.isNewline) {
            var text = readableText(String(line))
            guard !text.isEmpty else { continue }
            let bullet = ["- ", "* ", "+ ", "• "].contains { text.hasPrefix($0) }
            let heading = text.hasPrefix("#") && text.drop(while: { $0 == "#" }).first == " "
            if bullet { text.removeFirst(2) }
            if heading { text = String(text.drop(while: { $0 == "#" || $0 == " " })) }

            let style = NSMutableParagraphStyle()
            style.lineSpacing = 2
            style.paragraphSpacing = heading ? DesignTokens.Space.sm : DesignTokens.Space.md
            if bullet {
                style.headIndent = 18
                style.tabStops = [NSTextTab(textAlignment: .left, location: style.headIndent)]
            }
            let paragraph = NSMutableAttributedString(string: text, attributes: [
                .font: heading ? emphasis : body, .foregroundColor: DesignTokens.text, .paragraphStyle: style
            ])
            if bullet {
                let first = (text as NSString).range(of: ". ")
                let length = first.location == NSNotFound ? paragraph.length : NSMaxRange(first) - 1
                paragraph.addAttribute(.font, value: emphasis, range: NSRange(location: 0, length: length))
                paragraph.insert(NSAttributedString(string: "•\t", attributes: [
                    .font: emphasis, .foregroundColor: DesignTokens.accentDisplay, .paragraphStyle: style
                ]), at: 0)
            }
            if result.length > 0 {
                result.append(NSAttributedString(string: "\n", attributes: result.attributes(at: result.length - 1, effectiveRange: nil)))
            }
            result.append(paragraph)
        }
        if result.length == 0 {
            return NSAttributedString(string: "No release notes were published for this version.",
                                      attributes: [.font: body, .foregroundColor: DesignTokens.textMuted])
        }
        return result
    }

    private static func readableText(_ line: String) -> String {
        // The release template includes a screenshot table. Keep its captions
        // without importing untrusted HTML or instantiating remote attachments.
        line.replacingOccurrences(of: #"(?i)<img\b[^>]*?\balt="([^"]*)"[^>]*>"#, with: "$1", options: .regularExpression)
            .replacingOccurrences(of: #"(?i)</?(?:table|tbody|thead|tr|td|th|img|br|p)\b[^>]*>"#, with: " ", options: .regularExpression)
            .replacingOccurrences(of: #"!?\[([^\]]+)\]\(https?://[^)\s]+\)"#, with: "$1", options: .regularExpression)
            .replacingOccurrences(of: #"\*\*([^*]+)\*\*"#, with: "$1", options: .regularExpression)
            .trimmingCharacters(in: .whitespaces)
    }
}
