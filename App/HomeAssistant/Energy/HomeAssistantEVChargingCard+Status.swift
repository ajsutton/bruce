extension HomeAssistantEVChargingCard {
  var status: String {
    if store.isLoading && store.mode == nil {
      return copy.checkingMode
    }
    if store.hasCurrentPartialData {
      return store.mode.map { copy.updating(copy.chargingModeDescription($0)) }
        ?? copy.updating
    }
    if store.isRefreshing {
      return store.mode.map { copy.lastKnown(copy.chargingModeDescription($0)) } ?? copy.updating
    }
    if !store.isLive {
      return store.mode.map {
        copy.lastKnown(copy.chargingModeDescription($0))
      } ?? copy.modeUnavailable
    }
    return store.mode.map(copy.chargingModeDescription) ?? copy.modeUnavailable
  }

  var progressLabel: String {
    store.isChanging ? copy.changingChargingMode : copy.checkingChargingMode
  }

  var accessibilityValue: String {
    if store.isChanging {
      return "\(store.mode.map(copy.chargingModeTitle) ?? copy.requestedMode). \(copy.updating)"
    }
    if store.hasCurrentPartialData {
      return store.mode.map { copy.updating(copy.chargingModeTitle($0)) } ?? copy.updating
    }
    if store.isRefreshing {
      return store.mode.map {
        copy.updating(lastKnown: copy.chargingModeTitle($0))
      } ?? copy.updating
    }
    if store.isLoading, let currentMode = store.mode {
      return "\(copy.chargingModeTitle(currentMode)). \(copy.checkingCurrentMode)"
    }
    guard store.isLive else {
      return store.mode.map { copy.lastKnown(copy.chargingModeTitle($0)) } ?? copy.unavailable
    }
    return store.mode.map(copy.chargingModeTitle) ?? copy.unavailable
  }
}
