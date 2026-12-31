import Foundation
import XCTest

@testable import AirsweeperKit

final class ConnectionRegressionTests: XCTestCase {
  @MainActor func testSetupExplainsPlainHTTP() async throws {
    let viewer = Viewer(server: try Server("http://sample.invalid")) { _ in
      throw URLError(.appTransportSecurityRequiresSecureConnection)
    }
    do {
      try await viewer.checkConnection()
      XCTFail("Expected a blocked address")
    } catch {
      XCTAssertTrue(error.localizedDescription.contains("HTTPS"), "Suggest HTTPS for blocked HTTP")
    }
  }

  @MainActor func testSearchAllowsMoreTimeThanSetup() async throws {
    let viewer = Viewer(server: try Server("https://sample.invalid")) { request in
      if request.url?.path == "/readyz" {
        XCTAssertLessThanOrEqual(request.timeoutInterval, 12, "Keep setup quick")
      } else {
        XCTAssertGreaterThan(request.timeoutInterval, 12)
      }
      throw URLError(.timedOut)
    }
    _ = try? await viewer.checkConnection()
    _ = try? await viewer.search()
  }
}
