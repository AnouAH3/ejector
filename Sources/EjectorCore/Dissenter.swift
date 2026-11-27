import Foundation

/// A process DiskArbitration named as the reason an unmount was refused.
///
/// `diskutil unmount` prints, on failure:
///
///     Volume Samsung T7 on disk7s1 failed to unmount: dissented by PID 73316 (/…/Python)
///     Dissenter parent PPID 73297 (/bin/bash)
///
/// That PID is the most precise attribution macOS offers without root, and it is
/// exactly what the system's own alert fails to show.
public struct Dissenter: Equatable, Codable {
    public let pid: Int32
    public let executablePath: String?
    public let parentPid: Int32?
    public let parentExecutablePath: String?

    public init(pid: Int32, executablePath: String?, parentPid: Int32?, parentExecutablePath: String?) {
        self.pid = pid
        self.executablePath = executablePath
        self.parentPid = parentPid
        self.parentExecutablePath = parentExecutablePath
    }
}

public enum DissenterParser {
    public static func parse(_ output: String) -> Dissenter? {
        var pid: Int32?
        var executablePath: String?
        var parentPid: Int32?
        var parentExecutablePath: String?

        for rawLine in output.split(whereSeparator: \.isNewline) {
            let line = String(rawLine)

            if let marker = line.range(of: "dissented by PID ") {
                let rest = line[marker.upperBound...]
                let digits = rest.prefix { $0.isNumber }
                guard let parsed = Int32(digits) else { continue }
                pid = parsed
                executablePath = parenthesizedValue(in: String(rest.dropFirst(digits.count)))
            } else if let marker = line.range(of: "Dissenter parent PPID ") {
                let rest = line[marker.upperBound...]
                let digits = rest.prefix { $0.isNumber }
                if let parsed = Int32(digits) {
                    parentPid = parsed
                }
                parentExecutablePath = parenthesizedValue(in: String(rest.dropFirst(digits.count)))
            }
        }

        guard let pid else { return nil }
        return Dissenter(
            pid: pid,
            executablePath: executablePath,
            parentPid: parentPid,
            parentExecutablePath: parentExecutablePath
        )
    }

    private static func parenthesizedValue(in text: String) -> String? {
        guard let open = text.firstIndex(of: "("),
              let close = text.lastIndex(of: ")"),
              open < close
        else { return nil }
        let value = text[text.index(after: open)..<close]
        return value.isEmpty ? nil : String(value)
    }
}
