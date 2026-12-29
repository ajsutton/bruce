import XCTest

@testable import Bruce

final class HomeEnergyBatteryPresentationTests: XCTestCase {
  private let locale = Locale(identifier: "en_AU")

  func testBatteryPresentationShowsChargingAndDischargingWithOppositeSigns() {
    let charging = HomeEnergyMetricPresentation.battery(
      stateOfCharge: 8, powerKilowatts: -1.5, mode: .standard, locale: locale
    )
    let discharging = HomeEnergyMetricPresentation.battery(
      stateOfCharge: 8, powerKilowatts: 1.5, mode: .standard, locale: locale
    )

    XCTAssertEqual(charging.value, "8%")
    XCTAssertEqual(charging.supplementaryReading?.value, "+1.5 kW")
    XCTAssertEqual(charging.supplementaryReading?.color, .green)
    XCTAssertEqual(charging.accessibilityValue, "8%, Charging, +1.5 kW")
    XCTAssertEqual(discharging.supplementaryReading?.value, "-1.5 kW")
    XCTAssertEqual(discharging.supplementaryReading?.color, .red)
    XCTAssertEqual(discharging.accessibilityValue, "8%, Discharging, -1.5 kW")
  }

  func testBatteryPresentationUsesNeutralPowerWhenIdleOrUnavailable() {
    for power in [-0.04, 0, 0.04] {
      let idle = HomeEnergyMetricPresentation.battery(
        stateOfCharge: 100, powerKilowatts: power, mode: .standard, locale: locale
      )
      XCTAssertEqual(idle.supplementaryReading?.value, "0.0 kW")
      XCTAssertEqual(idle.supplementaryReading?.color, .secondary)
    }
    let unavailable = HomeEnergyMetricPresentation.battery(
      stateOfCharge: 100, powerKilowatts: nil, mode: .standard, locale: locale
    )
    XCTAssertEqual(unavailable.supplementaryReading?.value, "—")
    XCTAssertEqual(unavailable.supplementaryReading?.color, .secondary)
    XCTAssertEqual(unavailable.accessibilityValue, "100%, Battery power unavailable")
  }

  func testBatteryPresentationShowsPowerWhenLevelIsUnavailable() {
    let reading = HomeEnergyMetricPresentation.battery(
      stateOfCharge: nil, powerKilowatts: -12.5, mode: .standard, locale: locale
    )
    XCTAssertEqual(reading.value, "—")
    XCTAssertEqual(reading.supplementaryReading?.value, "+12.5 kW")
    XCTAssertEqual(reading.accessibilityValue, "Unavailable, Charging, +12.5 kW")
  }
}
