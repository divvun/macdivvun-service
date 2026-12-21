import Foundation

/// What was found in a text, kept for the questions that follow about it.
///
/// macOS asks about a text, then about what is left of it after the first thing
/// found, and so on to its end.
struct Checked<Finding> {
    private let text: NSString
    private let findings: [Finding]
    private let range: WritableKeyPath<Finding, NSRange>

    init(text: String, findings: [Finding], range: WritableKeyPath<Finding, NSRange>) {
        self.text = text as NSString
        self.findings = findings
        self.range = range
    }

    /// What was found in `text`, if that is the text, or the end of it from
    /// where a word starts.
    func findings(in text: String) -> [Finding]? {
        let start = self.text.length - (text as NSString).length
        guard start >= 0, canStart(at: start),
              (self.text.substring(from: start) as NSString).isEqual(to: text) else { return nil }
        return findings.compactMap { finding in
            var finding = finding
            finding[keyPath: range].location -= start
            return finding[keyPath: range].location >= 0 ? finding : nil
        }
    }

    private func canStart(at start: Int) -> Bool {
        if start == 0 || findings.contains(where: { NSMaxRange($0[keyPath: range]) == start }) { return true }
        return Unicode.Scalar(text.character(at: start - 1))?.properties.isWhitespace == true
    }
}
