import Foundation
import SwiftUI

#if canImport(Translation)
import Translation

/// 真机 iPadOS 系统级本地翻译桥接（模拟器中不执行真实模型调用，由错误提示引导切换或真机验证）。
@MainActor
public final class SystemTranslationBridge: ObservableObject, DirectTranslationProvider {
    private struct PendingJob: Sendable {
        let text: String
        let continuation: CheckedContinuation<String, Error>
    }

    @Published public var activeConfiguration: TranslationSession.Configuration?
    private var pendingJob: PendingJob?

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

        if let existing = pendingJob {
            pendingJob = nil
            existing.continuation.resume(throwing: CancellationError())
        }

        return try await withCheckedThrowingContinuation { continuation in
            pendingJob = PendingJob(text: text, continuation: continuation)
            if let current = activeConfiguration,
               current.source == source,
               current.target == target {
                activeConfiguration?.invalidate()
            } else {
                activeConfiguration = TranslationSession.Configuration(source: source, target: target)
            }
        }
        #endif
    }

    private func popPendingJob() -> PendingJob? {
        let job = pendingJob
        pendingJob = nil
        return job
    }

    public nonisolated func handleSession(_ session: TranslationSession) async {
        guard let job = await popPendingJob() else { return }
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
