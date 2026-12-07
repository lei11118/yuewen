import Foundation
import SwiftUI

#if canImport(Translation)
@preconcurrency import Translation

/// 真机 iPadOS 系统级本地翻译桥接（模拟器中不执行真实模型调用，由错误提示引导切换或真机验证）。
@MainActor
public final class SystemTranslationBridge: ObservableObject, DirectTranslationProvider {
    private struct PendingJob: Sendable {
        let id: UUID
        let text: String
        let continuation: CheckedContinuation<String, Error>
    }

    @Published public var activeConfiguration: TranslationSession.Configuration?
    private var pendingJob: PendingJob?
    private var pendingTimeoutTask: Task<Void, Never>?

    public init() {}

    public func translateDirectly(text: String, sourceLanguage: String, targetLanguage: String) async throws -> String {
        #if targetEnvironment(simulator)
        throw DirectTranslationFallbackError.requiresPhysicalDeviceTranslationSession
        #else
        let source = Locale.Language(identifier: sourceLanguage)
        let target = Locale.Language(identifier: targetLanguage)
        let availability = LanguageAvailability()
        let status = await availability.status(from: source, to: target)
        guard status != .unsupported else {
            throw DirectTranslationFallbackError.requiresPhysicalDeviceTranslationSession
        }

        if let existing = popPendingJob() {
            existing.continuation.resume(throwing: CancellationError())
        }

        let jobID = UUID()
        return try await withTaskCancellationHandler {
            try await withCheckedThrowingContinuation { continuation in
                pendingJob = PendingJob(id: jobID, text: text, continuation: continuation)
                pendingTimeoutTask = Task { @MainActor [weak self] in
                    try? await Task.sleep(nanoseconds: 20_000_000_000)
                    guard !Task.isCancelled else { return }
                    self?.cancelPendingJob(
                        id: jobID,
                        error: DirectTranslationFallbackError.requiresPhysicalDeviceTranslationSession
                    )
                }
                if let current = activeConfiguration,
                   current.source == source,
                   current.target == target {
                    activeConfiguration?.invalidate()
                } else {
                    activeConfiguration = TranslationSession.Configuration(source: source, target: target)
                }
            }
        } onCancel: {
            Task { @MainActor [weak self] in
                self?.cancelPendingJob(id: jobID, error: CancellationError())
            }
        }
        #endif
    }

    private func cancelPendingJob(id: UUID, error: Error) {
        guard let current = pendingJob, current.id == id else { return }
        pendingJob = nil
        pendingTimeoutTask?.cancel()
        pendingTimeoutTask = nil
        current.continuation.resume(throwing: error)
    }

    private func popPendingJob() -> PendingJob? {
        let job = pendingJob
        pendingJob = nil
        pendingTimeoutTask?.cancel()
        pendingTimeoutTask = nil
        return job
    }

    public func handleSession(_ session: TranslationSession) async {
        guard let job = popPendingJob() else { return }
        do {
            let response = try await session.translate(job.text)
            job.continuation.resume(returning: response.targetText)
        } catch {
            job.continuation.resume(throwing: error)
        }
    }
}

public struct SystemTranslationAttachment: ViewModifier {
    @ObservedObject var bridge: SystemTranslationBridge

    public func body(content: Content) -> some View {
        content.translationTask(bridge.activeConfiguration) { session in
            await bridge.handleSession(session)
        }
    }
}

public extension View {
    func attachSystemTranslation(bridge: SystemTranslationBridge) -> some View {
        modifier(SystemTranslationAttachment(bridge: bridge))
    }
}
#endif
