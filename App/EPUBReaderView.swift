import SwiftUI

/// 原生 EPUB 章节阅读视图（第 4.2 节 P1 核心阅读能力）：
/// 采用纸张衬线/无衬线排印，点击任意单词或段落即可唤醒语境翻译、发音朗读、加入词典、摘录至知识库或记忆卡片。
public struct EPUBReaderView: View {
    @Bindable var model: PrototypeWorkspaceModel
    @State private var fontSize: CGFloat = 18.0
    @State private var useSerifFont: Bool = true
    @State private var selectedWordToken: String = ""

    public init(model: PrototypeWorkspaceModel) {
        self.model = model
    }

    public var body: some View {
        if let book = model.currentEPUBBook {
            let chapters = book.chapters
            let safeIdx = max(0, min(chapters.count - 1, model.activePageIndex))
            let chapter = chapters[safeIdx]

            HStack(spacing: 0) {
                // 左侧章节目录轻栏
                VStack(alignment: .leading, spacing: 10) {
                    VStack(alignment: .leading, spacing: 2) {
                        Text(book.title)
                            .font(.subheadline.weight(.semibold))
                            .foregroundStyle(YuewenTheme.Colors.primaryText)
                            .lineLimit(2)
                        Text(book.author)
                            .font(.caption)
                            .foregroundStyle(YuewenTheme.Colors.secondaryText)
                    }
                    .padding(.horizontal, 12)
                    .padding(.top, 14)

                    Divider().overlay(YuewenTheme.Colors.hairlineBorder)

                    ScrollView {
                        LazyVStack(alignment: .leading, spacing: 4) {
                            ForEach(chapters) { ch in
                                let active = ch.index == safeIdx
                                Button {
                                    model.updateEPUBChapterLayer(chapterIndex: ch.index)
                                } label: {
                                    HStack(spacing: 6) {
                                        Text("\(ch.index + 1)")
                                            .font(.caption2.monospacedDigit())
                                            .foregroundStyle(active ? YuewenTheme.Colors.sumiInk : YuewenTheme.Colors.secondaryText)
                                            .frame(width: 22, alignment: .trailing)
                                        Text(ch.title)
                                            .font(.caption.weight(active ? .semibold : .regular))
                                            .foregroundStyle(active ? YuewenTheme.Colors.sumiInk : YuewenTheme.Colors.primaryText)
                                            .lineLimit(2)
                                            .multilineTextAlignment(.leading)
                                        Spacer()
                                    }
                                    .padding(.horizontal, 10)
                                    .padding(.vertical, 7)
                                    .background(
                                        active ? YuewenTheme.Colors.sumiInk.opacity(0.10) : Color.clear,
                                        in: RoundedRectangle(cornerRadius: 8)
                                    )
                                }
                                .buttonStyle(.plain)
                            }
                        }
                        .padding(.horizontal, 8)
                    }
                }
                .frame(width: 224)
                .background(YuewenTheme.Colors.paperSurface)

                Divider().overlay(YuewenTheme.Colors.hairlineBorder)

                // 中央正文纸张区域
                ScrollView {
                    VStack(alignment: .leading, spacing: 18) {
                        // 排版调节顶栏
                        HStack(spacing: 12) {
                            Text("第 \(chapter.index + 1) / \(chapters.count) 章")
                                .font(.caption.monospacedDigit())
                                .foregroundStyle(YuewenTheme.Colors.secondaryText)
                            Spacer()
                            Button(useSerifFont ? "衬线体" : "无衬线") {
                                useSerifFont.toggle()
                            }
                            .font(.caption.weight(.medium))
                            .buttonStyle(.bordered)
                            .tint(YuewenTheme.Colors.sumiInk)

                            Button {
                                fontSize = max(14, fontSize - 1.5)
                            } label: {
                                Text("A-")
                            }
                            .buttonStyle(.bordered)
                            .controlSize(.small)

                            Button {
                                fontSize = min(28, fontSize + 1.5)
                            } label: {
                                Text("A+")
                            }
                            .buttonStyle(.bordered)
                            .controlSize(.small)
                        }

                        Text(chapter.title)
                            .font(.system(size: fontSize + 8, weight: .bold, design: useSerifFont ? .serif : .default))
                            .foregroundStyle(YuewenTheme.Colors.primaryText)

                        Divider().overlay(YuewenTheme.Colors.hairlineBorder)

                        ForEach(Array(chapter.paragraphs.enumerated()), id: \.offset) { pIdx, para in
                            VStack(alignment: .leading, spacing: 6) {
                                Text(para)
                                    .font(.system(size: fontSize, weight: .regular, design: useSerifFont ? .serif : .default))
                                    .lineSpacing(8)
                                    .foregroundStyle(YuewenTheme.Colors.primaryText)
                                    .textSelection(.enabled)

                                // 交互式可点按词条速查行（点按生词直接触发语境翻译与发音）
                                ScrollView(.horizontal, showsIndicators: false) {
                                    HStack(spacing: 5) {
                                        ForEach(tokenizeParagraph(para).prefix(18), id: \.self) { token in
                                            let isPicked = selectedWordToken == token
                                            Button(token) {
                                                selectedWordToken = token
                                                model.selectWordInEPUB(
                                                    word: token,
                                                    contextSentence: para,
                                                    chapterIndex: chapter.index
                                                )
                                            }
                                            .font(.caption2)
                                            .padding(.horizontal, 6)
                                            .padding(.vertical, 3)
                                            .background(
                                                isPicked
                                                    ? YuewenTheme.Colors.sumiInk.opacity(0.16)
                                                    : YuewenTheme.Colors.deskBackground.opacity(0.75),
                                                in: Capsule()
                                            )
                                            .foregroundStyle(isPicked ? YuewenTheme.Colors.sumiInk : YuewenTheme.Colors.secondaryText)
                                            .buttonStyle(.plain)
                                        }
                                    }
                                }
                                .opacity(0.88)
                            }
                            .id(pIdx)
                        }

                        // 上下一章导航
                        HStack {
                            Button("← 上一章") {
                                model.updateEPUBChapterLayer(chapterIndex: max(0, safeIdx - 1))
                            }
                            .buttonStyle(.bordered)
                            .disabled(safeIdx == 0)

                            Spacer()

                            Button("下一章 →") {
                                model.updateEPUBChapterLayer(chapterIndex: min(chapters.count - 1, safeIdx + 1))
                            }
                            .buttonStyle(.borderedProminent)
                            .tint(YuewenTheme.Colors.sumiInk)
                            .disabled(safeIdx >= chapters.count - 1)
                        }
                        .padding(.top, 20)
                    }
                    .padding(32)
                    .frame(maxWidth: 740, alignment: .leading)
                    .background(YuewenTheme.Colors.paperSurface, in: RoundedRectangle(cornerRadius: 16))
                    .overlay(
                        RoundedRectangle(cornerRadius: 16)
                            .strokeBorder(YuewenTheme.Colors.hairlineBorder, lineWidth: 0.8)
                    )
                    .padding(.vertical, 24)
                    .padding(.horizontal, 28)
                    .frame(maxWidth: .infinity)
                }
                .background(YuewenTheme.Colors.deskBackground)
            }
        } else {
            ContentUnavailableView(
                "未加载 EPUB 文档",
                systemImage: "book.closed",
                description: Text("请从文库导入或选择一本 EPUB 书籍。")
            )
        }
    }

    private func tokenizeParagraph(_ paragraph: String) -> [String] {
        let components = paragraph
            .components(separatedBy: CharacterSet.alphanumerics.inverted)
            .filter { $0.count >= 2 }
        var seen: Set<String> = []
        var unique: [String] = []
        for token in components {
            let lower = token.lowercased()
            if seen.insert(lower).inserted {
                unique.append(token)
            }
        }
        return unique
    }
}
