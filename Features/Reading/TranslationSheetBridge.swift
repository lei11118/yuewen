import Foundation
import SwiftUI

#if canImport(Translation)
@preconcurrency import Translation

/// 真机 iPadOS 系统级本地神经翻译桥接（支持单条直译与可见视口批量整句翻译）：
/// - 采用 FIFO 安全队列管理请求与活跃语言对切换；
/// - 绝不覆盖未完成任务，配合任务取消与超时保护避免 CheckedContinuation 永久挂起；
/// - 模拟器中因系统未搭载神经翻译模型权重，抛出提示供切换或回落本地对齐底座。
@MainActor
public final class SystemTranslationBridge: ObservableObject, DirectTranslationProvider {
    private struct PendingBatchJob: Sendable {
        let id: UUID
        let texts: [String]
        let sourceLanguage: String
        let targetLanguage: String
        let continuation: CheckedContinuation<[String], Error>
        var timeoutTask: Task<Void, Never>?
    }

    @Published public var activeConfiguration: TranslationSession.Configuration?
    private var pendingQueue: [PendingBatchJob] = []
    private var configuredSourceIdentifier: String?
    private var configuredTargetIdentifier: String?
    private static var pairInstalledCache: [String: (installed: Bool, checkedAt: Date)] = [:]

    public init() {}

    /// 严格检查本地语言包是否「已安装 (.installed)」：
    /// 绝不为未安装的 `.supported` 语言对自动设置 `TranslationSession.Configuration`，彻底杜绝系统「所需下载」弹窗反复打断阅读。
    public static func isPairInstalled(sourceLanguage: String, targetLanguage: String) async -> Bool {
        #if targetEnvironment(simulator)
        return false
        #else
        if isSamePrimaryLanguage(sourceLanguage, targetLanguage) {
            return false
        }
        let cacheKey = "\(sourceLanguage.lowercased())->\(targetLanguage.lowercased())"
        let now = Date()
        if let hit = pairInstalledCache[cacheKey], now.timeIntervalSince(hit.checkedAt) < 30.0 {
            return hit.installed
        }
        let source = Locale.Language(identifier: sourceLanguage)
        let target = Locale.Language(identifier: targetLanguage)
        let availability = LanguageAvailability()
        let status = await availability.status(from: source, to: target)
        let installed = (status == .installed)
        pairInstalledCache[cacheKey] = (installed, now)
        return installed
        #endif
    }

    public static func invalidateAvailabilityCache() {
        pairInstalledCache.removeAll()
    }

    public static func isSamePrimaryLanguage(_ a: String, _ b: String) -> Bool {
        let pa = a.lowercased().split(separator: "-").first.map(String.init) ?? a.lowercased()
        let pb = b.lowercased().split(separator: "-").first.map(String.init) ?? b.lowercased()
        return !pa.isEmpty && pa == pb
    }

    public func translateDirectly(text: String, sourceLanguage: String, targetLanguage: String) async throws -> String {
        let results = try await translateBatch(texts: [text], sourceLanguage: sourceLanguage, targetLanguage: targetLanguage)
        return results.first ?? ""
    }

    /// 批量翻译当前屏幕可见句子集合：仅在源/目标语言包均已本机安装 (.installed) 时唤起系统 TranslationSession，永不弹出下载提示窗。
    public func translateBatch(texts: [String], sourceLanguage: String, targetLanguage: String) async throws -> [String] {
        guard !texts.isEmpty else { return [] }
        #if targetEnvironment(simulator)
        throw DirectTranslationFallbackError.requiresPhysicalDeviceTranslationSession
        #else
        guard await Self.isPairInstalled(sourceLanguage: sourceLanguage, targetLanguage: targetLanguage) else {
            throw DirectTranslationFallbackError.requiresPhysicalDeviceTranslationSession
        }

        let jobID = UUID()
        return try await withTaskCancellationHandler {
            try await withCheckedThrowingContinuation { continuation in
                var job = PendingBatchJob(
                    id: jobID,
                    texts: texts,
                    sourceLanguage: sourceLanguage,
                    targetLanguage: targetLanguage,
                    continuation: continuation,
                    timeoutTask: nil
                )
                job.timeoutTask = Task { @MainActor [weak self] in
                    try? await Task.sleep(nanoseconds: 22_000_000_000)
                    guard !Task.isCancelled else { return }
                    self?.failPendingJob(
                        id: jobID,
                        error: DirectTranslationFallbackError.requiresPhysicalDeviceTranslationSession
                    )
                }
                pendingQueue.append(job)
                wakeSessionIfNeeded(sourceLanguage: sourceLanguage, targetLanguage: targetLanguage)
            }
        } onCancel: {
            Task { @MainActor [weak self] in
                self?.failPendingJob(id: jobID, error: CancellationError())
            }
        }
        #endif
    }

    private func wakeSessionIfNeeded(sourceLanguage: String, targetLanguage: String) {
        if configuredSourceIdentifier == sourceLanguage,
           configuredTargetIdentifier == targetLanguage,
           activeConfiguration != nil {
            activeConfiguration?.invalidate()
        } else {
            configuredSourceIdentifier = sourceLanguage
            configuredTargetIdentifier = targetLanguage
            activeConfiguration = TranslationSession.Configuration(
                source: Locale.Language(identifier: sourceLanguage),
                target: Locale.Language(identifier: targetLanguage)
            )
        }
    }

    private func failPendingJob(id: UUID, error: Error) {
        guard let idx = pendingQueue.firstIndex(where: { $0.id == id }) else { return }
        var job = pendingQueue.remove(at: idx)
        job.timeoutTask?.cancel()
        job.timeoutTask = nil
        job.continuation.resume(throwing: error)
    }

    private func popNextJob(matchingSource src: String?, target tgt: String?) -> PendingBatchJob? {
        guard !pendingQueue.isEmpty else { return nil }
        if let src, let tgt,
           let idx = pendingQueue.firstIndex(where: { $0.sourceLanguage == src && $0.targetLanguage == tgt }) {
            var job = pendingQueue.remove(at: idx)
            job.timeoutTask?.cancel()
            job.timeoutTask = nil
            return job
        }
        if src == nil || tgt == nil {
            var job = pendingQueue.removeFirst()
            job.timeoutTask?.cancel()
            job.timeoutTask = nil
            return job
        }
        return nil
    }

    public func handleSession(_ session: TranslationSession) async {
        let srcID = configuredSourceIdentifier
        let tgtID = configuredTargetIdentifier

        while let job = popNextJob(matchingSource: srcID, target: tgtID) {
            do {
                var translatedTexts: [String] = []
                translatedTexts.reserveCapacity(job.texts.count)
                for text in job.texts {
                    let response = try await session.translate(text)
                    translatedTexts.append(response.targetText)
                }
                job.continuation.resume(returning: translatedTexts)
            } catch {
                job.continuation.resume(throwing: error)
            }
        }

        // 若队列中尚存不同语言对的等待任务，无缝切换下一组语种配置继续排空
        if let nextJob = pendingQueue.first {
            wakeSessionIfNeeded(sourceLanguage: nextJob.sourceLanguage, targetLanguage: nextJob.targetLanguage)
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
