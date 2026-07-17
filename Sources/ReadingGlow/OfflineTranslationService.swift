import Foundation

/// A small bridge to the optional Argos Translate runtime. The runtime and its
/// model live in Application Support, never inside the app bundle or repository.
actor OfflineTranslationService {
    enum Availability {
        case ready
        case needsInstallation
        case pythonUnavailable
        case unavailable(String)
    }

    private let fileManager = FileManager.default
    private let engineRoot: URL
    private let helperURL: URL?
    private var worker: OfflineTranslationWorker?

    init() {
        let applicationSupport = (try? FileManager.default.url(
            for: .applicationSupportDirectory,
            in: .userDomainMask,
            appropriateFor: nil,
            create: true
        )) ?? FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent("Library/Application Support")

        engineRoot = applicationSupport.appendingPathComponent("Reading Glow/OfflineEngine", isDirectory: true)
        helperURL = Bundle.main.url(forResource: "offline_translate", withExtension: "py")
    }

    func availability() async -> Availability {
        guard let helperURL else {
            return .unavailable("应用内的离线翻译安装程序不完整")
        }

        if fileManager.isExecutableFile(atPath: enginePython.path) {
            do {
                let response = try await invoke(
                    executable: enginePython,
                    arguments: [helperURL.path, "--root", engineRoot.path, "status"]
                )
                return try decodedStatus(from: response) == "ready" ? .ready : .needsInstallation
            } catch {
                return .unavailable("离线翻译包已损坏或没有准备完成")
            }
        }

        return bootstrapPython() == nil ? .pythonUnavailable : .needsInstallation
    }

    func install() async throws {
        await stopWorker()
        guard let helperURL else {
            throw OfflineTranslationError("应用内的离线翻译安装程序不完整")
        }
        guard let python = bootstrapPython() else {
            throw OfflineTranslationError("未找到 Python 3。请先安装 Command Line Tools 或 Python 3。")
        }

        let response = try await invoke(
            executable: python,
            arguments: [helperURL.path, "--root", engineRoot.path, "install"]
        )
        guard try decodedStatus(from: response) == "ready" else {
            throw OfflineTranslationError("离线英译简中包没有正确安装")
        }
    }

    func translate(_ text: String) async throws -> String {
        guard let helperURL else {
            throw OfflineTranslationError("应用内的离线翻译安装程序不完整")
        }
        guard fileManager.isExecutableFile(atPath: enginePython.path) else {
            throw OfflineTranslationError("离线翻译包尚未安装")
        }

        do {
            let worker = try existingOrNewWorker(helperURL: helperURL)
            return try await worker.translate(text)
        } catch {
            await stopWorker()
            throw error
        }
    }

    private var enginePython: URL {
        engineRoot.appendingPathComponent("venv/bin/python", isDirectory: false)
    }

    private func existingOrNewWorker(helperURL: URL) throws -> OfflineTranslationWorker {
        if let worker {
            return worker
        }
        let newWorker = try OfflineTranslationWorker(
            executable: enginePython,
            arguments: [helperURL.path, "--root", engineRoot.path, "serve"]
        )
        worker = newWorker
        return newWorker
    }

    private func stopWorker() async {
        guard let worker else { return }
        self.worker = nil
        await worker.stop()
    }

    private func bootstrapPython() -> URL? {
        var candidates = [
            "/usr/bin/python3",
            "/opt/homebrew/bin/python3",
            "/usr/local/bin/python3"
        ]

        if let path = ProcessInfo.processInfo.environment["PATH"] {
            candidates += path.split(separator: ":").map { "\($0)/python3" }
        }

        for candidate in candidates {
            let url = URL(fileURLWithPath: candidate)
            if fileManager.isExecutableFile(atPath: url.path) {
                return url
            }
        }
        return nil
    }

    private func decodedStatus(from response: String) throws -> String {
        let payload = try Self.decodedPayload(from: response)
        guard payload.ok, let status = payload.status else {
            throw OfflineTranslationError(payload.error ?? "离线翻译组件没有返回状态")
        }
        return status
    }

    fileprivate nonisolated static func decodedPayload(from response: String) throws -> OfflineResponse {
        guard let data = response.data(using: .utf8) else {
            throw OfflineTranslationError("无法读取离线翻译组件的返回内容")
        }

        do {
            return try JSONDecoder().decode(OfflineResponse.self, from: data)
        } catch {
            throw OfflineTranslationError("离线翻译组件返回了无法识别的内容")
        }
    }

    private func invoke(executable: URL, arguments: [String]) async throws -> String {
        try await withCheckedThrowingContinuation { continuation in
            let process = Process()
            let standardOutput = Pipe()
            let standardError = Pipe()
            process.executableURL = executable
            process.arguments = arguments
            process.standardOutput = standardOutput
            process.standardError = standardError

            process.terminationHandler = { finishedProcess in
                let outputData = standardOutput.fileHandleForReading.readDataToEndOfFile()
                let errorData = standardError.fileHandleForReading.readDataToEndOfFile()
                let output = String(data: outputData, encoding: .utf8) ?? ""
                let error = String(data: errorData, encoding: .utf8) ?? ""

                if finishedProcess.terminationStatus == 0 {
                    continuation.resume(returning: output)
                } else {
                    let message = error.trimmingCharacters(in: .whitespacesAndNewlines)
                    if !message.isEmpty {
                        continuation.resume(throwing: OfflineTranslationError(message))
                    } else if let payload = try? Self.decodedPayload(from: output), let problem = payload.error {
                        continuation.resume(throwing: OfflineTranslationError(problem))
                    } else {
                        continuation.resume(throwing: OfflineTranslationError("离线翻译组件退出异常（代码 \(finishedProcess.terminationStatus)）"))
                    }
                }
            }

            do {
                try process.run()
            } catch {
                continuation.resume(throwing: OfflineTranslationError("无法启动离线翻译组件：\(error.localizedDescription)"))
            }
        }
    }
}

/// One helper process stays alive for the app's lifetime and keeps the model in
/// memory. The first translation warms it up; following translations avoid
/// Python startup and model-loading work.
private actor OfflineTranslationWorker {
    private struct PendingTranslation {
        let text: String
        let continuation: CheckedContinuation<String, Error>
    }

    private let process: Process
    private let input: FileHandle
    private let output: FileHandle
    private var pendingTranslations: [PendingTranslation] = []
    private var isProcessing = false

    init(executable: URL, arguments: [String]) throws {
        let process = Process()
        let input = Pipe()
        let output = Pipe()
        let errors = Pipe()
        process.executableURL = executable
        process.arguments = arguments
        process.standardInput = input
        process.standardOutput = output
        process.standardError = errors

        do {
            try process.run()
        } catch {
            throw OfflineTranslationError("无法启动离线翻译引擎：\(error.localizedDescription)")
        }

        self.process = process
        self.input = input.fileHandleForWriting
        self.output = output.fileHandleForReading
    }

    func translate(_ text: String) async throws -> String {
        try await withCheckedThrowingContinuation { continuation in
            pendingTranslations.append(PendingTranslation(text: text, continuation: continuation))
            guard !isProcessing else { return }
            isProcessing = true
            Task { await self.processPendingTranslations() }
        }
    }

    func stop() {
        let queuedTranslations = pendingTranslations
        pendingTranslations.removeAll()
        for pendingTranslation in queuedTranslations {
            pendingTranslation.continuation.resume(throwing: OfflineTranslationError("离线翻译引擎已停止"))
        }

        guard process.isRunning else { return }
        input.closeFile()
        process.terminate()
    }

    private func processPendingTranslations() async {
        while !pendingTranslations.isEmpty {
            let pendingTranslation = pendingTranslations.removeFirst()
            do {
                guard process.isRunning else {
                    throw OfflineTranslationError("离线翻译引擎意外退出")
                }

                let request = try JSONEncoder().encode(["text": pendingTranslation.text])
                input.write(request)
                input.write(Data([0x0A]))

                let line = try await Self.readLine(from: output)
                let payload = try OfflineTranslationService.decodedPayload(from: line)
                guard payload.ok, let translation = payload.translation, !translation.isEmpty else {
                    throw OfflineTranslationError(payload.error ?? "离线翻译没有返回结果")
                }
                pendingTranslation.continuation.resume(returning: translation)
            } catch {
                pendingTranslation.continuation.resume(throwing: error)
            }
        }
        isProcessing = false
    }

    private nonisolated static func readLine(from handle: FileHandle) async throws -> String {
        try await withCheckedThrowingContinuation { continuation in
            DispatchQueue.global(qos: .userInitiated).async {
                var data = Data()
                while true {
                    let byte = handle.readData(ofLength: 1)
                    guard !byte.isEmpty else {
                        continuation.resume(throwing: OfflineTranslationError("离线翻译引擎没有返回结果"))
                        return
                    }
                    if byte[byte.startIndex] == 0x0A {
                        break
                    }
                    data.append(byte)
                }

                guard let line = String(data: data, encoding: .utf8) else {
                    continuation.resume(throwing: OfflineTranslationError("无法读取离线翻译引擎的返回内容"))
                    return
                }
                continuation.resume(returning: line)
            }
        }
    }
}

private struct OfflineResponse: Decodable {
    let ok: Bool
    let status: String?
    let translation: String?
    let error: String?
}

private struct OfflineTranslationError: LocalizedError {
    let message: String

    init(_ message: String) {
        self.message = message
    }

    var errorDescription: String? { message }
}
