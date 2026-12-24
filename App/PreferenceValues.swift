import Foundation

protocol PreferenceValues {
  func object(forKey defaultName: String) -> Any?
  func data(forKey defaultName: String) -> Data?
  func dictionary(forKey defaultName: String) -> [String: Any]?
  func set(_ value: Any?, forKey defaultName: String)
  func removeObject(forKey defaultName: String)
}

extension UserDefaults: PreferenceValues {}
