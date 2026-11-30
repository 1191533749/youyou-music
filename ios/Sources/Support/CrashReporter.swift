import Foundation
import Darwin

private let crashLogPath: String = {
    let dir = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)[0].path
    return dir + "/crash.log"
}()

private let stderrPath: String = {
    let dir = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)[0].path
    return dir + "/stderr.log"
}()

private func recordCrash(_ msg: String) {
    try? msg.write(toFile: crashLogPath, atomically: true, encoding: .utf8)
}

func yyBreadcrumb(_ s: String) {
    let line = "YY " + s + "\n"
    if let d = line.data(using: .utf8) {
        FileHandle.standardError.write(d)
    }
}

private let signalHandler: @convention(c) (Int32) -> Void = { sig in
    let msg = "SIGNAL \(sig)\n"
    _ = msg.withCString { write(STDERR_FILENO, $0, strlen($0)) }
    _ = msg.withCString { cstr in
        let fd = open(crashLogPath, O_WRONLY | O_CREAT | O_TRUNC, 0o644)
        if fd >= 0 {
            _ = write(fd, cstr, strlen(cstr))
            close(fd)
        }
        return 0
    }
}

final class CrashReporter {
    static let shared = CrashReporter()

    func install() {
        freopen(stderrPath, "a", stderr)
        NSSetUncaughtExceptionHandler { ex in
            let symbols = ex.callStackSymbols.joined(separator: "\n")
            recordCrash("NSException: " + ex.name.rawValue + "\n" + (ex.reason ?? "") + "\n---\n" + symbols)
        }
        signal(SIGABRT, signalHandler)
        signal(SIGTRAP, signalHandler)
        signal(SIGILL, signalHandler)
        signal(SIGSEGV, signalHandler)
        signal(SIGBUS, signalHandler)
    }

    var existing: String? {
        try? String(contentsOfFile: crashLogPath, encoding: .utf8)
    }

    var stderrTail: String? {
        guard let s = try? String(contentsOfFile: stderrPath, encoding: .utf8) else { return nil }
        let lines = s.components(separatedBy: "\n").filter { !$0.isEmpty }
        guard !lines.isEmpty else { return nil }
        return lines.suffix(8).joined(separator: "\n")
    }
}
