import ImageIO
import XCTest

@testable import Bruce

@MainActor
final class BruceGatewayAvatarStoreTests: XCTestCase {
  func testRemovingAnAvatarSourceDiscardsEvenALateImage() async throws {
    let store = BruceGatewayAvatarStore()
    let url = try XCTUnwrap(URL(string: "https://bruce.thesuttons.name/avatar.webp"))
    let agent = OpenClawAgent(id: "bruce", gatewayAvatarURL: url)
    let source = try XCTUnwrap(agent.avatar)
    let firstImage = try makeImage()
    let secondImage = try makeImage()
    store.updateSources(in: [agent])

    let started = expectation(description: "Initial avatar request started")
    var reply: CheckedContinuation<CGImage?, Never>?
    let pending = Task {
      await store.image(for: source) {
        await withCheckedContinuation { continuation in
          reply = continuation
          started.fulfill()
        }
      }
    }
    await fulfillment(of: [started], timeout: 3)

    store.updateSources(in: [])
    XCTAssertNil(store.cachedImage(for: source))
    store.updateSources(in: [agent])
    let image = await store.image(for: source) { secondImage }
    XCTAssertTrue(image === secondImage)

    reply?.resume(returning: firstImage)
    let late = await pending.value
    XCTAssertFalse(late === firstImage)
    XCTAssertTrue(store.cachedImage(for: source) === secondImage)
  }

  func testCancellingOneReaderDoesNotWaitForOrCancelTheSharedLoad() async throws {
    let store = BruceGatewayAvatarStore()
    let url = try XCTUnwrap(URL(string: "https://bruce.thesuttons.name/avatar.webp"))
    let agent = OpenClawAgent(id: "bruce", gatewayAvatarURL: url)
    let source = try XCTUnwrap(agent.avatar)
    let image = try makeImage()
    store.updateSources(in: [agent])

    let started = expectation(description: "Shared avatar request started")
    let cancelled = expectation(
      description: "Cancelled reader returned before the transfer finished")
    var reply: CheckedContinuation<CGImage?, Never>?
    let first = Task {
      let received = await store.image(for: source) {
        await withCheckedContinuation { continuation in
          reply = continuation
          started.fulfill()
        }
      }
      XCTAssertNil(received)
      cancelled.fulfill()
    }
    await fulfillment(of: [started], timeout: 3)

    first.cancel()
    await fulfillment(of: [cancelled], timeout: 3)
    let second = Task {
      await store.image(for: source) {
        XCTFail("The first reader's cancellation must not start a replacement request")
        return nil
      }
    }
    reply?.resume(returning: image)
    let shared = await second.value

    XCTAssertTrue(shared === image)
  }

  private func makeImage() throws -> CGImage {
    let data = try XCTUnwrap(
      Data(base64Encoded: "UklGRhwAAABXRUJQVlA4TA8AAAAvAAAAAAcQ/Y/+ByKi/wEA"))
    let source = try XCTUnwrap(CGImageSourceCreateWithData(data as CFData, nil))
    return try XCTUnwrap(CGImageSourceCreateImageAtIndex(source, 0, nil))
  }
}
