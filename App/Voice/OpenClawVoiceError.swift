enum OpenClawVoiceError: Error {
  case signInRequired
  case slackLinkRequired
  case agentAccessDenied
  case duplicateServer
  case accountStorageUnavailable
  case protocolFailure
  case unavailable
  case microphoneDenied
  case disconnected
  case gateway(String)
}
