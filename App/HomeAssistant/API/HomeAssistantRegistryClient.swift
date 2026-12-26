import Foundation

protocol HomeAssistantClimateMetadataLoading: Sendable {
  func loadClimateMetadata() async throws -> [String: HomeAssistantClimateMetadata]
}

protocol HomeAssistantGarageDoorRegistryLoading: Sendable {
  func loadGarageDoorRegistry() async throws -> HomeAssistantGarageDoorRegistry
}

struct HomeAssistantClimateMetadata: Equatable, Sendable {
  let damperEntityID: String?
  let icon: String?
  let kind: HomeAssistantTemperatureReading.Kind
  let floor: HomeAssistantClimateFloor?
  let presetLabels: [HomeAssistantClimatePresetLabel]

  init(
    icon: String?,
    kind: HomeAssistantTemperatureReading.Kind,
    floor: HomeAssistantClimateFloor? = nil,
    presetLabels: [HomeAssistantClimatePresetLabel] = [],
    damperEntityID: String? = nil
  ) {
    self.damperEntityID = damperEntityID
    self.icon = icon
    self.kind = kind
    self.floor = floor
    self.presetLabels = presetLabels
  }
}

struct HomeAssistantRegistryClient:
  HomeAssistantClimateMetadataLoading, HomeAssistantGarageDoorRegistryLoading
{
  private let commands: any HomeAssistantWebSocketCommanding

  init(
    commands: any HomeAssistantWebSocketCommanding
  ) {
    self.commands = commands
  }

  func loadClimateMetadata() async throws -> [String: HomeAssistantClimateMetadata] {
    var responses = try await requestRegistries(["entity", "device", "area", "floor", "label"])
    let entities: [HomeAssistantRegistryEntity] = try registryResult(responses.next())
    let devices: [HomeAssistantRegistryDevice] = try registryResult(responses.next())
    let areas: [HomeAssistantRegistryArea] = try registryResult(responses.next())
    let floors: [HomeAssistantRegistryFloor] = try registryResult(responses.next())
    let labels: [HomeAssistantRegistryLabel] = try registryResult(responses.next())
    return Self.climateMetadata(
      entities: entities, devices: devices, areas: areas, floors: floors, labels: labels
    )
  }

  func loadGarageDoorRegistry() async throws -> HomeAssistantGarageDoorRegistry {
    var responses = try await requestRegistries(["entity", "device"])
    let entities: [HomeAssistantRegistryEntity] = try registryResult(responses.next())
    let devices: [HomeAssistantRegistryDevice] = try registryResult(responses.next())
    return Self.garageDoorRegistry(entities: entities, devices: devices)
  }

  static func garageDoorRegistry(
    entities: [HomeAssistantRegistryEntity],
    devices: [HomeAssistantRegistryDevice]
  ) -> HomeAssistantGarageDoorRegistry {
    HomeAssistantGarageDoorRegistry(
      deviceIDByEntityID: entities.reduce(into: [:]) { result, entity in
        guard let deviceID = entity.deviceID else { return }
        result[entity.id] = deviceID
      },
      deviceNameByID: devices.reduce(into: [:]) { result, device in
        guard let name = device.nameByUser ?? device.name else { return }
        result[device.id] = name
      }
    )
  }

  static func climateMetadata(
    entities: [HomeAssistantRegistryEntity],
    devices: [HomeAssistantRegistryDevice],
    areas: [HomeAssistantRegistryArea],
    floors: [HomeAssistantRegistryFloor] = [],
    labels: [HomeAssistantRegistryLabel] = []
  ) -> [String: HomeAssistantClimateMetadata] {
    let devicesByID = devices.reduce(into: [:]) { devicesByID, device in
      devicesByID[device.id] = device
    }
    let areasByID = areas.reduce(into: [:]) { areasByID, area in
      areasByID[area.id] = area
    }
    let floorsByID = floors.reduce(into: [:]) { floorsByID, floor in
      floorsByID[floor.id] = floor
    }
    let labelsByID = labels.reduce(into: [:]) { labelsByID, label in
      labelsByID[label.id] = label
    }

    return entities.reduce(into: [:]) { metadata, entity in
      guard entity.id.hasPrefix("climate.") else {
        return
      }
      let areaID = entity.areaID ?? entity.deviceID.flatMap { devicesByID[$0]?.areaID }
      let registryArea = areaID.flatMap { areasByID[$0] }
      let registryFloor = registryArea?.floorID.flatMap { floorsByID[$0] }
      let deviceLabelIDs = entity.deviceID.flatMap { devicesByID[$0]?.labelIDs } ?? []
      let presetLabels = climatePresetLabels(
        labelIDs: Set(entity.labelIDs + deviceLabelIDs + (registryArea?.labelIDs ?? [])),
        labelsByID: labelsByID
      )
      metadata[entity.id] = HomeAssistantClimateMetadata(
        icon: entity.icon ?? registryArea?.icon ?? entity.originalIcon,
        kind: kind(for: entity),
        floor: registryFloor.map {
          HomeAssistantClimateFloor(id: $0.id, name: $0.name, level: $0.level)
        },
        presetLabels: presetLabels,
        damperEntityID: entities.first {
          $0.id.hasPrefix("cover.") && $0.platform == "airtouch5"
            && entity.platform == "airtouch5" && kind(for: entity) == .zone
            && entity.deviceID != nil && $0.deviceID == entity.deviceID
            && $0.uniqueID == entity.uniqueID.map { "\($0)_open_percentage" }
        }?.id
      )
    }
  }

  private static func climatePresetLabels(
    labelIDs: Set<String>,
    labelsByID: [String: HomeAssistantRegistryLabel]
  ) -> [HomeAssistantClimatePresetLabel] {
    labelIDs.compactMap { id in
      guard let label = labelsByID[id],
        label.name.range(of: climatePresetLabelPrefix, options: [.anchored, .caseInsensitive])
          != nil
      else {
        return nil
      }
      let name = label.name
        .dropFirst(climatePresetLabelPrefix.count)
        .trimmingCharacters(in: .whitespacesAndNewlines)
      guard !name.isEmpty else { return nil }
      return HomeAssistantClimatePresetLabel(id: id, name: name)
    }
    .sorted { $0.name.localizedStandardCompare($1.name) == .orderedAscending }
  }

  private static let climatePresetLabelPrefix = "Climate preset:"

  private static func kind(
    for entity: HomeAssistantRegistryEntity
  ) -> HomeAssistantTemperatureReading.Kind {
    guard entity.platform == "airtouch5", let uniqueID = entity.uniqueID else {
      return .other
    }
    if identifier(uniqueID, hasPrefix: "ac_") {
      return .airConditioner
    }
    if identifier(uniqueID, hasPrefix: "zone_") {
      return .zone
    }
    return .other
  }

  private static func identifier(_ identifier: String, hasPrefix prefix: String) -> Bool {
    guard identifier.hasPrefix(prefix) else {
      return false
    }
    return Int(identifier.dropFirst(prefix.count)) != nil
  }

  private func requestRegistries(_ registries: [String]) async throws -> IndexingIterator<[Data]> {
    let responses = try await commands.performBatch(
      registries.map {
        HomeAssistantWebSocketCommand(type: "config/\($0)_registry/list")
      })
    return responses.makeIterator()
  }

  private func registryResult<Result: Decodable>(_ data: Data?) throws -> Result {
    guard let data else { throw HomeAssistantAPIError.invalidResponse }
    let response = try decode(
      HomeAssistantWebSocketResult<Result>.self,
      from: data
    )
    guard response.type == "result", response.success,
      let result = response.result
    else {
      throw HomeAssistantAPIError.invalidResponse
    }
    return result
  }

  private func decode<Message: Decodable>(
    _ type: Message.Type,
    from data: Data
  ) throws -> Message {
    do {
      return try JSONDecoder().decode(type, from: data)
    } catch {
      throw HomeAssistantAPIError.invalidResponse
    }
  }
}

private struct HomeAssistantWebSocketResult<Result: Decodable>: Decodable {
  let type: String
  let success: Bool
  let result: Result?
}
