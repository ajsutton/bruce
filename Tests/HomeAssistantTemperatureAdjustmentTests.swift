import XCTest

@testable import Bruce

final class HomeAssistantTemperatureAdjustmentTests: XCTestCase {
  func testHalfDegreeTargetMovesToTheAdjacentWholeDegree() {
    let reading = zone(target: 24.5, step: 1)

    XCTAssertEqual(reading.adjustedValue(in: .increase), 25)
    XCTAssertEqual(reading.adjustedValue(in: .decrease), 24)
  }

  func testWholeDegreeTargetMovesByTheAdvertisedStep() {
    let reading = zone(target: 24, step: 1)

    XCTAssertEqual(reading.adjustedValue(in: .increase), 25)
    XCTAssertEqual(reading.adjustedValue(in: .decrease), 23)
  }

  func testZoneMovesInHalfDegreesWhenAdvertised() {
    let reading = zone(target: 25, step: 0.5)

    XCTAssertEqual(reading.adjustedValue(in: .increase), 25.5)
    XCTAssertEqual(reading.adjustedValue(in: .decrease), 24.5)
  }

  func testAdjustmentGridStartsAtTheReportedMinimum() {
    let reading = zone(target: 24, step: 1, minimum: 16.5)

    XCTAssertEqual(reading.adjustedValue(in: .increase), 24.5)
    XCTAssertEqual(reading.adjustedValue(in: .decrease), 23.5)
  }

  func testAdjustmentCanReachTheReportedMaximumFromBetweenSteps() {
    let reading = zone(target: 24.5, step: 1, maximum: 25)

    XCTAssertEqual(reading.adjustedValue(in: .increase), 25)
    XCTAssertNil(reading.replacingTargetValue(25).adjustedValue(in: .increase))
  }

  func testAdjustmentCanReachAMaximumThatFallsBetweenSteps() {
    let reading = zone(target: 25, step: 1, maximum: 25.5)

    XCTAssertEqual(reading.adjustedValue(in: .increase), 25.5)
    XCTAssertEqual(reading.replacingTargetValue(25.5).adjustedValue(in: .decrease), 25)
  }

  func testDecimalStepsReachTheAdvertisedLimitWithoutSkippingAValue() {
    let reading = zone(target: 25.1, step: 0.1, maximum: 25.2)

    XCTAssertEqual(reading.adjustedValue(in: .increase), 25.2)
    XCTAssertEqual(reading.adjustedValue(in: .decrease), 25)
  }

  private func zone(
    target: Double,
    step: Double,
    minimum: Double = 16,
    maximum: Double = 32
  ) -> HomeAssistantTemperatureReading {
    HomeAssistantTemperatureReading(
      id: "climate.lounge", name: "Lounge", value: 25, targetValue: target,
      unit: "°C", powerState: .poweredOn, kind: .zone, minimumTargetValue: minimum,
      maximumTargetValue: maximum, targetValueStep: step
    )
  }
}
