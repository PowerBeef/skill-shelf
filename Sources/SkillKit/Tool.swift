import Foundation

/// Runs a command line tool and collects what it prints.
enum Tool {
    struct Output: Sendable {
        let text: String
        let errors: String
        let succeeded: Bool
        let timedOut: Bool
    }

    static func run(
        _ executable: URL, _ arguments: [String], in folder: URL, environment: [String: String] = [:],
        timeout: TimeInterval, discardsOutput: Bool = false
    ) async throws -> Output {
        try await withCheckedThrowingContinuation { continuation in
            DispatchQueue.global(qos: .userInitiated).async {
                continuation.resume(with: Result {
                    try runBlocking(
                        executable, arguments, in: folder, environment: environment, timeout: timeout,
                        discardsOutput: discardsOutput)
                })
            }
        }
    }

    private final class Box: @unchecked Sendable {
        var data = Data()
        var timedOut = false
    }

    private static func runBlocking(
        _ executable: URL, _ arguments: [String], in folder: URL, environment: [String: String], timeout: TimeInterval,
        discardsOutput: Bool
    ) throws -> Output {
        let process = Process()
        process.executableURL = executable
        process.arguments = arguments
        process.currentDirectoryURL = folder
        process.environment = ProcessInfo.processInfo.environment.merging(environment) { $1 }
        let output = Pipe(), errors = Pipe()
        process.standardOutput = discardsOutput ? FileHandle.nullDevice : output
        process.standardError = discardsOutput ? FileHandle.nullDevice : errors
        process.standardInput = FileHandle.nullDevice
        try process.run()

        let box = Box(), group = DispatchGroup(), pid = process.processIdentifier
        let limit = DispatchWorkItem { box.timedOut = true; kill(pid, SIGTERM) }
        // An interactive shell ignores the polite request.
        let lastResort = DispatchWorkItem { kill(pid, SIGKILL) }
        DispatchQueue.global().asyncAfter(deadline: .now() + timeout, execute: limit)
        DispatchQueue.global().asyncAfter(deadline: .now() + timeout + 2, execute: lastResort)
        var data = Data()
        if !discardsOutput {
            // Read both pipes at once. Otherwise a full one would block the tool forever.
            let errorHandle = errors.fileHandleForReading
            DispatchQueue.global().async(group: group) { box.data = errorHandle.readDataToEndOfFile() }
            data = output.fileHandleForReading.readDataToEndOfFile()
        }
        process.waitUntilExit()
        limit.cancel()
        lastResort.cancel()
        group.wait()

        return Output(
            text: String(decoding: data, as: UTF8.self), errors: String(decoding: box.data, as: UTF8.self),
            succeeded: process.terminationStatus == 0, timedOut: box.timedOut)
    }
}
