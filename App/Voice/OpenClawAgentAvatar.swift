import ImageIO
import SwiftUI

struct OpenClawAgentAvatar: View {
  let agent: OpenClawAgent
  var size: CGFloat = 56
  @Environment(\.bruceVoiceStore) private var store
  @State private var thumbnail: (source: OpenClawAgent.Avatar, image: CGImage)?

  var body: some View {
    Group {
      if let image = currentImage {
        Image(decorative: image, scale: 1).resizable().scaledToFill()
      } else if case .openClaw(let value) = agent.avatar,
        let url = URL(string: value), url.scheme == "https"
      {
        AsyncImage(url: url) { image in
          image.resizable().scaledToFill()
        } placeholder: {
          fallback
        }
      } else {
        fallback
      }
    }
    .frame(width: size, height: size)
    .clipShape(Circle())
    .accessibilityHidden(true)
    .task(id: agent.avatar) {
      thumbnail = nil
      guard let avatar = agent.avatar else { return }
      let image =
        switch avatar {
        case .openClaw(let value): await OpenClawAvatarCache.shared.image(for: value)
        case .gateway:
          await store?.gatewayAvatar(for: avatar)
        }
      guard !Task.isCancelled, let image else { return }
      thumbnail = (avatar, image)
    }
  }

  private var currentImage: CGImage? {
    guard let avatar = agent.avatar else { return nil }
    if thumbnail?.source == avatar { return thumbnail?.image }
    return store?.gatewayAvatars.cachedImage(for: avatar)
  }

  private var fallback: some View {
    ZStack {
      Circle().fill(.quaternary)
      Text(agent.identity?.emoji ?? String(agent.displayName.prefix(1)))
        .font(.system(size: size * 0.4, weight: .medium))
    }
  }
}
