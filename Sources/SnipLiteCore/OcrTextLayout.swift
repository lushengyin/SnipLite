import CoreGraphics
import Foundation

/// OCR 识别出的一行文字及其在图片中的位置（左上原点、像素坐标）。
public struct OcrLine: Equatable, Sendable {
    public var text: String
    public var bounds: CGRect

    public init(text: String, bounds: CGRect) {
        self.text = text
        self.bounds = bounds
    }
}

/// 整理过阅读顺序和段落格式的一行文字。
public struct OcrFormattedLine: Equatable, Sendable {
    public var text: String
    public var bounds: CGRect
    /// 插在该行第一个字符前的空白：换行、段落空行或缩进空格。
    public var prefix: String

    public init(text: String, bounds: CGRect, prefix: String) {
        self.text = text
        self.bounds = bounds
        self.prefix = prefix
    }
}

/// 把 OCR 的视觉行整理成尽量贴近原版的阅读顺序和段落格式：
/// - 多栏排版按栏读取，而不是逐行左右交错
/// - 段落之间插入空行
/// - 保留行首缩进
public enum OcrTextLayout {
    public static func format(_ input: [OcrLine]) -> [OcrFormattedLine] {
        let lines = input.filter {
            !$0.text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
        }
        guard !lines.isEmpty else { return [] }

        let metrics = Metrics(lines: lines)
        let groups = orderedGroups(lines, baseX: metrics.contentMinX, metrics: metrics)

        var result: [OcrFormattedLine] = []
        for group in groups {
            let ordered = group.lines.sorted(by: readingOrderSort)
            for (index, line) in ordered.enumerated() {
                let prefix: String
                if result.isEmpty {
                    prefix = indentPrefix(for: line, baseX: group.baseX, metrics: metrics)
                } else if index == 0 {
                    prefix = "\n\n" + indentPrefix(for: line, baseX: group.baseX, metrics: metrics)
                } else {
                    prefix = "\n" + indentPrefix(for: line, baseX: group.baseX, metrics: metrics)
                }
                result.append(OcrFormattedLine(text: line.text, bounds: line.bounds, prefix: prefix))
            }
        }
        return result
    }

    // MARK: - 版面分析

    private struct Group {
        var lines: [OcrLine]
        var baseX: CGFloat
    }

    private struct Metrics {
        let medianHeight: CGFloat
        let paragraphGapThreshold: CGFloat
        let minColumnGutter: CGFloat
        let contentMinX: CGFloat
        let contentWidth: CGFloat

        init(lines: [OcrLine]) {
            let heights = lines.map { max($0.bounds.height, 1) }.sorted()
            medianHeight = heights[heights.count / 2]
            contentMinX = lines.map { $0.bounds.minX }.min() ?? 0
            let contentMaxX = lines.map { $0.bounds.maxX }.max() ?? 0
            contentWidth = max(contentMaxX - contentMinX, 1)

            // 统计同一列中相邻行的常规行距；用下四分位避免段落间距拉高基准
            var gaps: [CGFloat] = []
            for line in lines {
                var nearest: CGFloat?
                for other in lines {
                    guard other.bounds.minY > line.bounds.minY else { continue }
                    let overlap = min(line.bounds.maxX, other.bounds.maxX)
                        - max(line.bounds.minX, other.bounds.minX)
                    let minWidth = max(min(line.bounds.width, other.bounds.width), 1)
                    guard overlap >= minWidth * 0.5 else { continue }
                    let gap = max(0, other.bounds.minY - line.bounds.maxY)
                    if nearest == nil || gap < nearest! { nearest = gap }
                }
                if let nearest { gaps.append(nearest) }
            }
            gaps.sort()
            let normalGap: CGFloat = gaps.count >= 2
                ? gaps[min(gaps.count - 1, gaps.count / 4)]
                : 0
            paragraphGapThreshold = max(normalGap * 1.8, medianHeight * 0.45)
            minColumnGutter = max(medianHeight * 1.1, 12)
        }
    }

    private static func orderedGroups(_ lines: [OcrLine], baseX: CGFloat,
                                      metrics: Metrics) -> [Group] {
        guard lines.count > 1 else {
            return [Group(lines: lines, baseX: baseX)]
        }

        // 先按栏拆分；标题等跨栏行会阻止垂直切分，再退回到上下分段
        if let split = verticalSplit(lines, metrics: metrics) {
            let leftBase = split.left.map { $0.bounds.minX }.min() ?? baseX
            let rightBase = split.right.map { $0.bounds.minX }.min() ?? baseX
            return orderedGroups(split.left, baseX: leftBase, metrics: metrics)
                + orderedGroups(split.right, baseX: rightBase, metrics: metrics)
        }

        if let split = horizontalSplit(lines, metrics: metrics) {
            return orderedGroups(split.top, baseX: baseX, metrics: metrics)
                + orderedGroups(split.bottom, baseX: baseX, metrics: metrics)
        }

        return [Group(lines: lines, baseX: baseX)]
    }

    private static func verticalSplit(_ lines: [OcrLine],
                                      metrics: Metrics) -> (left: [OcrLine], right: [OcrLine])? {
        let sorted = lines.sorted { $0.bounds.minX < $1.bounds.minX }
        guard sorted.count >= 2 else { return nil }

        var maxX = sorted[0].bounds.maxX
        var candidates: [(gap: CGFloat, cut: CGFloat)] = []
        for line in sorted.dropFirst() {
            let gap = line.bounds.minX - maxX
            if gap >= metrics.minColumnGutter {
                candidates.append((gap, (maxX + line.bounds.minX) / 2))
            }
            maxX = max(maxX, line.bounds.maxX)
        }
        guard !candidates.isEmpty else { return nil }

        let minWidth = metrics.contentWidth * 0.12
        for candidate in candidates.sorted(by: { $0.gap > $1.gap }) {
            let left = lines.filter { $0.bounds.midX < candidate.cut }
            let right = lines.filter { $0.bounds.midX >= candidate.cut }
            guard !left.isEmpty, !right.isEmpty else { continue }

            let leftWidth = (left.map { $0.bounds.maxX }.max() ?? 0)
                - (left.map { $0.bounds.minX }.min() ?? 0)
            let rightWidth = (right.map { $0.bounds.maxX }.max() ?? 0)
                - (right.map { $0.bounds.minX }.min() ?? 0)
            guard leftWidth >= minWidth, rightWidth >= minWidth else { continue }

            let leftTop = left.map { $0.bounds.minY }.min() ?? 0
            let leftBottom = left.map { $0.bounds.maxY }.max() ?? 0
            let rightTop = right.map { $0.bounds.minY }.min() ?? 0
            let rightBottom = right.map { $0.bounds.maxY }.max() ?? 0
            guard min(leftBottom, rightBottom) - max(leftTop, rightTop) > 0 else { continue }

            return (left, right)
        }
        return nil
    }

    private static func horizontalSplit(_ lines: [OcrLine],
                                        metrics: Metrics) -> (top: [OcrLine], bottom: [OcrLine])? {
        let sorted = lines.sorted { $0.bounds.minY < $1.bounds.minY }
        guard sorted.count >= 2 else { return nil }

        var maxY = sorted[0].bounds.maxY
        var best: (gap: CGFloat, cut: CGFloat)?
        for line in sorted.dropFirst() {
            let gap = line.bounds.minY - maxY
            if gap >= metrics.paragraphGapThreshold {
                if best == nil || gap > best!.gap {
                    best = (gap, (maxY + line.bounds.minY) / 2)
                }
            }
            maxY = max(maxY, line.bounds.maxY)
        }
        guard let best else { return nil }

        let top = lines.filter { $0.bounds.midY < best.cut }
        let bottom = lines.filter { $0.bounds.midY >= best.cut }
        guard !top.isEmpty, !bottom.isEmpty else { return nil }
        return (top, bottom)
    }

    // MARK: - 行内格式

    private static func readingOrderSort(_ a: OcrLine, _ b: OcrLine) -> Bool {
        if abs(a.bounds.minY - b.bounds.minY) < 1 {
            return a.bounds.minX < b.bounds.minX
        }
        return a.bounds.minY < b.bounds.minY
    }

    private static func indentPrefix(for line: OcrLine, baseX: CGFloat,
                                     metrics: Metrics) -> String {
        let indent = max(0, line.bounds.minX - baseX)
        // 只处理正常的段落/列表缩进，居中的大偏移不硬塞空格
        guard indent > metrics.medianHeight * 0.6,
              indent <= metrics.medianHeight * 3 else { return "" }
        let spaceWidth = max(metrics.medianHeight * 0.45, 1)
        let count = min(12, max(1, Int((indent / spaceWidth).rounded())))
        return String(repeating: " ", count: count)
    }
}
