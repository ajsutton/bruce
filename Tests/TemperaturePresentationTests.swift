import XCTest

@testable import Bruce

@MainActor
final class TemperaturePresentationTests: XCTestCase {
  func testValuesAtDisplayedPrecisionHaveTheSamePresentation() {
    let current = [
      reading(id: "first", value: 22.41),
      reading(id: "second", value: 23.41),
    ]
    let samePresentation = [
      reading(id: "first", value: 22.44),
      reading(id: "second", value: 23.44),
    ]
    let changedPresentation = [
      reading(id: "first", value: 22.46),
      reading(id: "second", value: 23.44),
    ]

    XCTAssertTrue(
      HomeAssistantTemperaturePresentation.matches(
        current,
        samePresentation
      )
    )
    XCTAssertFalse(
      HomeAssistantTemperaturePresentation.matches(
        current,
        changedPresentation
      )
    )
  }

  func testControlTemperatureChangeUpdatesPresentationWhenRoomTemperaturesAreUnchanged() {
    let current = [
      reading(id: "air-conditioner", value: 21, kind: .airConditioner),
      reading(id: "room", value: 22.4),
    ]
    let candidate = [
      reading(id: "air-conditioner", value: 28, kind: .airConditioner),
      reading(id: "room", value: 22.4),
    ]

    XCTAssertFalse(
      HomeAssistantTemperaturePresentation.matches(current, candidate)
    )
  }

  func testRoomCardEqualityTracksDisplayedTemperature() {
    let current = HomeAssistantTemperatureCard(
      reading: reading(id: "room", value: 22.41),
      mode: .standard
    )
    let samePresentation = HomeAssistantTemperatureCard(
      reading: reading(id: "room", value: 22.44),
      mode: .standard
    )
    let changedPresentation = HomeAssistantTemperatureCard(
      reading: reading(id: "room", value: 22.46),
      mode: .standard
    )

    XCTAssertEqual(current, samePresentation)
    XCTAssertNotEqual(current, changedPresentation)
  }

  func testAirConditionerCardEqualityTracksDisplayedControlTemperature() {
    let current = HomeAssistantAirConditionerCard(
      reading: reading(
        id: "air-conditioner",
        value: 22.41,
        kind: .airConditioner
      ),
      mode: .standard
    )
    let samePresentation = HomeAssistantAirConditionerCard(
      reading: reading(
        id: "air-conditioner",
        value: 22.44,
        kind: .airConditioner
      ),
      mode: .standard
    )
    let changedPresentation = HomeAssistantAirConditionerCard(
      reading: reading(
        id: "air-conditioner",
        value: 22.46,
        kind: .airConditioner
      ),
      mode: .standard
    )

    XCTAssertEqual(current, samePresentation)
    XCTAssertNotEqual(current, changedPresentation)
  }

  func testCurrentPartialTemperatureCardUsesUpdatingAccessibilityValue() {
    let reading = reading(id: "room", value: 22.4)
    let current = HomeAssistantTemperatureCard(
      reading: reading, mode: .standard, freshness: .updating)
    let cached = HomeAssistantTemperatureCard(
      reading: reading, mode: .standard, freshness: .lastKnown)
    let copy = TemperatureCopy(mode: .standard)
    XCTAssertTrue(current.powerAccessibilityValue.hasPrefix(copy.updating))
    XCTAssertFalse(current.powerAccessibilityValue.hasPrefix(copy.lastKnown))
    XCTAssertTrue(cached.powerAccessibilityValue.hasPrefix(copy.lastKnown))
    XCTAssertNotEqual(current, cached)
  }

  private func reading(
    id: String,
    value: Double,
    kind: HomeAssistantTemperatureReading.Kind = .other
  ) -> HomeAssistantTemperatureReading {
    HomeAssistantTemperatureReading(
      id: id,
      name: id.localizedCapitalized,
      value: value,
      targetValue: 23,
      unit: "°C",
      powerState: .poweredOn,
      kind: kind
    )
  }
}
