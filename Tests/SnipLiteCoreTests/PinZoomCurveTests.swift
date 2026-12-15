import XCTest
@testable import SnipLiteCore

final class PinZoomCurveTests: XCTestCase {
    func testZeroDeltaDoesNothing() {
        XCTAssertEqual(PinZoomCurve.factor(deltaY: 0, hasPreciseScrollingDeltas: false), 1)
        XCTAssertEqual(PinZoomCurve.factor(deltaY: 0, hasPreciseScrollingDeltas: true), 1)
    }

    func testWheelNotchIsSmallFixedStep() {
        let zoomIn = PinZoomCurve.factor(deltaY: 1, hasPreciseScrollingDeltas: false)
        XCTAssertEqual(zoomIn, exp(PinZoomCurve.wheelStep), accuracy: 0.0001)
        XCTAssertEqual(PinZoomCurve.factor(deltaY: -1, hasPreciseScrollingDeltas: false),
                       1 / zoomIn, accuracy: 0.0001)
        // 10 格累计约 1.65 倍，不会一格就跳很多
        XCTAssertEqual(pow(zoomIn, 10), exp(0.5), accuracy: 0.001)
    }

    func testPreciseScrollingScalesWithPixels() {
        let small = PinZoomCurve.factor(deltaY: 10, hasPreciseScrollingDeltas: true)
        let large = PinZoomCurve.factor(deltaY: 20, hasPreciseScrollingDeltas: true)
        XCTAssertEqual(small, exp(10 * PinZoomCurve.preciseSensitivity), accuracy: 0.0001)
        XCTAssertEqual(large, exp(20 * PinZoomCurve.preciseSensitivity), accuracy: 0.0001)
    }

    func testPerEventStepIsClamped() {
        let max = exp(PinZoomCurve.maxStep)
        XCTAssertEqual(PinZoomCurve.factor(deltaY: 1000, hasPreciseScrollingDeltas: true),
                       max, accuracy: 0.0001)
        XCTAssertEqual(PinZoomCurve.factor(deltaY: -1000, hasPreciseScrollingDeltas: false),
                       1 / max, accuracy: 0.0001)
    }
}
