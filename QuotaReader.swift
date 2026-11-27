import Foundation
import Darwin

struct WeeklyReading {
    let remaining: Int
    let reset: Date?

    func isCurrent(at now: Date) -> Bool {
        reset.map { $0 > now } ?? true
    }
}

struct ResetBank: Decodable {
    struct Credit: Decodable {
        let status: String
        let expiresAt: TimeInterval?
    }

    let availableCount: Int
    let credits: [Credit]?

    private enum CodingKeys: String, CodingKey { case availableCount, credits }

    init(from decoder: Decoder) throws {
        let values = try decoder.container(keyedBy: CodingKeys.self)
        availableCount = try values.decode(Int.self, forKey: .availableCount)
        guard availableCount >= 0 else { throw MeterError.account }
        // A summary can have a valid total but partial or unavailable detail rows.
        credits = try? values.decode([Credit].self, forKey: .credits)
    }

    var availableRows: [Credit] { (credits ?? []).filter { $0.status == "available" } }

    func expirations(after now: Date) -> [Date] {
        guard availableCount > 0 else { return [] }
        return availableRows.compactMap { $0.expiresAt.map(Date.init(timeIntervalSince1970:)) }
            .filter { $0 > now }.sorted()
    }
}

let expirationNotice: TimeInterval = 7 * 24 * 3600

// Round longer estimates; switch to hours for the last two days and minutes for the last hour.
func countdown(to date: Date?, from now: Date) -> String? {
    guard let date, date > now else { return nil }
    let seconds = date.timeIntervalSince(now)
    if seconds >= 48 * 3600 { return "\(Int((seconds / 86400).rounded()))d" }
    if seconds >= 3600 { return "\(Int((seconds / 3600).rounded()))h" }
    return seconds >= 60 ? "\(Int(seconds / 60))m" : "<1m"
}

struct BankDisplay {
    let count: Int?
    let expiringCount: Int
    let heading: String
    let detail: String
    let coverage: String?

    init(_ bank: ResetBank?, at now: Date) {
        count = bank?.availableCount
        guard let bank else {
            heading = "Banked resets unavailable"
            expiringCount = 0
            detail = "Waiting for a reset balance from Codex."
            coverage = nil
            return
        }
        let total = bank.availableCount
        heading = "\(total) banked reset" + (total == 1 ? "" : "s")
        let dates = bank.expirations(after: now)
        expiringCount = dates.prefix { $0.timeIntervalSince(now) <= expirationNotice }.count
        let known = bank.availableRows.count
        coverage = known > 0 && known < total ? "Expiration details for \(known) of \(total) resets" : nil
        if let first = dates.first {
            let stamp = first.formatted(.dateTime.weekday(.abbreviated).month(.abbreviated).day().hour().minute())
            switch expiringCount {
            case 0:
                detail = "Next expires " + stamp
            case 1:
                detail = "1 expires " + stamp
            default:
                detail = "\(expiringCount) expire within 7 days · First " + stamp
            }
        } else {
            if total == 0 { detail = "" }
            else if known < total { detail = "Expiration details unavailable" }
            else if bank.availableRows.allSatisfy({ $0.expiresAt == nil }) { detail = "No expiration date" }
            else { detail = "No upcoming expiration reported" }
        }
    }
}

struct AccountReading {
    let weekly: WeeklyReading?
    let bank: ResetBank?
    let checked: Date
}

enum MeterError: Error {
    case missingCLI, connection, timedOut, account, noWeek

    var message: String {
        switch self {
        case .missingCLI: return "The Codex CLI could not be found."
        case .connection: return "Couldn’t connect to Codex."
        case .timedOut: return "Codex took too long to respond."
        case .account: return "Couldn’t read this account’s allowance."
        case .noWeek: return "Codex hasn’t reported a current weekly limit."
        }
    }
}

private struct Window: Decodable {
    let usedPercent: Int
    let windowDurationMins: Int?
    let resetsAt: TimeInterval?
}

private struct Bucket: Decodable {
    let limitId: String?
    let primary: Window?
    let secondary: Window?
}

private struct Limits: Decodable {
    let rateLimits: Bucket?
    let rateLimitsByLimitId: [String: Bucket]?
    let rateLimitResetCredits: ResetBank?

    private enum CodingKeys: String, CodingKey { case rateLimits, rateLimitsByLimitId, rateLimitResetCredits }

    init(from decoder: Decoder) throws {
        let values = try decoder.container(keyedBy: CodingKeys.self)
        rateLimits = try? values.decode(Bucket.self, forKey: .rateLimits)
        rateLimitsByLimitId = try? values.decode([String: Bucket].self, forKey: .rateLimitsByLimitId)
        rateLimitResetCredits = try? values.decode(ResetBank.self, forKey: .rateLimitResetCredits)
    }
}

private func weeklyReading(_ limits: Limits, now: Date) -> WeeklyReading? {
    let bucket: Bucket?
    if let codex = limits.rateLimitsByLimitId?["codex"] {
        bucket = codex
    } else if let legacy = limits.rateLimits,
              legacy.limitId == "codex" || (legacy.limitId == nil && limits.rateLimitsByLimitId?.isEmpty != false) {
        bucket = legacy
    } else {
        bucket = nil
    }
    let weeks = [bucket?.primary, bucket?.secondary].compactMap { $0 }.filter { $0.windowDurationMins == 7 * 24 * 60 }
    guard weeks.count == 1, let week = weeks.first, (0...100).contains(week.usedPercent) else {
        return nil
    }
    let reading = WeeklyReading(remaining: 100 - week.usedPercent,
                                reset: week.resetsAt.map(Date.init(timeIntervalSince1970:)))
    return reading.isCurrent(at: now) ? reading : nil
}

func accountReading(from data: Data, now: Date = Date()) throws -> AccountReading {
    let limits = try JSONDecoder().decode(Limits.self, from: data)
    let weekly = weeklyReading(limits, now: now)
    guard weekly != nil || limits.rateLimitResetCredits != nil else { throw MeterError.noWeek }
    return AccountReading(weekly: weekly, bank: limits.rateLimitResetCredits, checked: now)
}

// The meter owns one stdio connection. Only initialization and account reads go over it.
final class QuotaReader {
    typealias Completion = (Result<AccountReading, MeterError>) -> Void
    private var server: Process?
    private var input: FileHandle?
    private var output: FileHandle?
    private var buffer = Data()
    private var ready = false
    private var nextID = 1
    private var expectedID: Int?
    private var completion: Completion?
    private var timeout: DispatchWorkItem?

    private func executable() -> URL? {
        let home = FileManager.default.homeDirectoryForCurrentUser.path
        #if arch(arm64)
        let arch = "arm64"
        let target = "aarch64"
        #else
        let arch = "x64"
        let target = "x86_64"
        #endif
        let fm = FileManager.default
        let apps = [home + "/Applications", "/Applications"].flatMap { folder in
            [folder + "/Codex.app/Contents/Resources/codex",
             folder + "/ChatGPT.app/Contents/Resources/codex-cli/bin/codex"]
        }
        var candidates = [UserDefaults.standard.string(forKey: "CodexCLIPath"),
                          home + "/.local/bin/codex", home + "/.npm-global/bin/codex"].compactMap { $0 }
        candidates += apps
        let path = ProcessInfo.processInfo.environment["PATH"] ?? ""
        candidates += path.split(separator: ":").filter { $0.hasPrefix("/") }.map { $0 + "/codex" }
        candidates += ["/opt/homebrew/bin/codex", "/usr/local/bin/codex", home + "/.volta/bin/codex"]
        guard let cli = candidates.first(where: fm.isExecutableFile(atPath:)) else { return nil }
        let url = URL(fileURLWithPath: cli)
        // npm's native binary runs without requiring the GUI session to find Node.
        let resolved = url.resolvingSymlinksInPath()
        if resolved.lastPathComponent == "codex.js" {
            let package = resolved.deletingLastPathComponent().deletingLastPathComponent()
            let relative = "node_modules/@openai/codex-darwin-" + arch + "/vendor/" + target + "-apple-darwin/bin/codex"
            let native = package.appendingPathComponent(relative)
            if fm.isExecutableFile(atPath: native.path) { return native }
        }
        return url
    }

    func restart() {
        if completion != nil { fail(.connection) } else { disconnect() }
    }

    func read(_ callback: @escaping Completion) {
        precondition(Thread.isMainThread && completion == nil)
        completion = callback
        let deadline = DispatchWorkItem { [weak self] in self?.fail(.timedOut) }
        timeout = deadline
        DispatchQueue.main.asyncAfter(deadline: .now() + 18, execute: deadline)
        if ready {
            request(method: "account/rateLimits/read", params: [:])
            return
        }
        guard let url = executable() else { fail(.missingCLI); return }
        let process = Process()
        let toServer = Pipe()
        let fromServer = Pipe()
        process.executableURL = url
        process.arguments = ["app-server"]
        var environment = ProcessInfo.processInfo.environment
        let searchPath = environment["PATH"] ?? "/usr/bin:/bin"
        environment["PATH"] = [url.deletingLastPathComponent().path, "/opt/homebrew/bin", "/usr/local/bin", searchPath]
            .joined(separator: ":")
        process.environment = environment
        process.currentDirectoryURL = FileManager.default.homeDirectoryForCurrentUser
        process.standardInput = toServer
        process.standardOutput = fromServer
        process.standardError = FileHandle.nullDevice
        process.terminationHandler = { [weak self] finished in
            DispatchQueue.main.async {
                guard let self, self.server === finished else { return }
                self.fail(.connection)
            }
        }
        server = process
        input = toServer.fileHandleForWriting
        output = fromServer.fileHandleForReading
        output?.readabilityHandler = { [weak self, weak process] handle in
            let chunk = handle.availableData
            if chunk.isEmpty { handle.readabilityHandler = nil }
            DispatchQueue.main.async {
                guard let self, let process, self.server === process else { return }
                if chunk.isEmpty { self.fail(.connection); return }
                self.receive(chunk)
            }
        }
        do {
            try process.run()
            request(method: "initialize", params: [
                "clientInfo": ["name": "codex_meter", "version": Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "development"],
                "capabilities": ["experimentalApi": false]
            ])
        } catch {
            fail(.connection)
        }
    }

    private func send(_ message: [String: Any]) throws {
        guard let input else { throw MeterError.connection }
        var data = try JSONSerialization.data(withJSONObject: message)
        data.append(10)
        try input.write(contentsOf: data)
    }

    private func request(method: String, params: [String: Any]) {
        let id = nextID
        nextID += 1
        expectedID = id
        do { try send(["method": method, "id": id, "params": params]) }
        catch { fail(.connection) }
    }

    private func receive(_ chunk: Data) {
        buffer.append(chunk)
        guard buffer.count < 4 * 1024 * 1024 else { fail(.connection); return }
        while let end = buffer.firstIndex(of: 10) {
            let line = buffer.prefix(upTo: end)
            buffer.removeSubrange(...end)
            guard let message = (try? JSONSerialization.jsonObject(with: line)) as? [String: Any],
                  let id = message["id"] as? Int, id == expectedID, message["method"] == nil else { continue }
            expectedID = nil
            guard let result = message["result"] as? [String: Any] else {
                fail(ready ? .account : .connection)
                return
            }
            if ready {
                do {
                    let data = try JSONSerialization.data(withJSONObject: result)
                    finish(.success(try accountReading(from: data)))
                } catch { finish(.failure(.noWeek)) }
            } else {
                do { try send(["method": "initialized"]) }
                catch { fail(.connection); return }
                ready = true
                request(method: "account/rateLimits/read", params: [:])
            }
        }
    }

    private func finish(_ result: Result<AccountReading, MeterError>) {
        timeout?.cancel()
        timeout = nil
        let callback = completion
        completion = nil
        callback?(result)
    }

    private func fail(_ error: MeterError) {
        disconnect()
        finish(.failure(error))
    }

    func disconnect() {
        let process = server
        server = nil
        ready = false
        expectedID = nil
        buffer = Data()
        timeout?.cancel()
        timeout = nil
        output?.readabilityHandler = nil
        output = nil
        try? input?.close()
        input = nil
        if let process, process.isRunning {
            process.terminate()
            DispatchQueue.main.asyncAfter(deadline: .now() + 2) {
                if process.isRunning { kill(process.processIdentifier, SIGKILL) }
            }
        }
    }
}
