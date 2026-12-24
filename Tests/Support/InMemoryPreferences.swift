import Foundation

final class InMemoryPreferences {
  private var values: [String: Any] = [:]

  func object(forKey defaultName: String) -> Any? {
    values[defaultName]
  }

  func data(forKey defaultName: String) -> Data? {
    values[defaultName] as? Data
  }

  func dictionary(forKey defaultName: String) -> [String: Any]? {
    values[defaultName] as? [String: Any]
  }

  func set(_ value: Any?, forKey defaultName: String) {
    values[defaultName] = value
  }

  func removeObject(forKey defaultName: String) {
    values[defaultName] = nil
  }
}
