import CoreGraphics
import Foundation

/// 滚轮缩放贴图时的灵敏度曲线。
/// 触控板按滚动像素连续缩放，鼠标滚轮按格数固定步进，并限制单次事件的幅度，
/// 避免高回报率滚轮或触控板一滑就缩放过头。
public enum PinZoomCurve {
    /// 单个滚动事件允许的最大缩放幅度（对数值，约 ±5%）。
    public static let maxStep: CGFloat = 0.05
    /// 触控板（精确滚动）每像素的缩放系数。
    public static let preciseSensitivity: CGFloat = 0.0025
    /// 鼠标滚轮每格的缩放系数。
    public static let wheelStep: CGFloat = 0.05

    public static func factor(deltaY: CGFloat, hasPreciseScrollingDeltas: Bool) -> CGFloat {
        guard deltaY != 0 else { return 1 }
        let step = hasPreciseScrollingDeltas
            ? deltaY * preciseSensitivity
            : deltaY * wheelStep
        let clamped = min(max(step, -maxStep), maxStep)
        return exp(clamped)
    }
}
