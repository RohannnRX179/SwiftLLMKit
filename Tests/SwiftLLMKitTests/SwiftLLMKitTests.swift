import Testing
@testable import SwiftLLMKit

@Suite("Package")
struct PackageTests {
    @Test func versionIsSet() {
        #expect(!SwiftLLMKit.version.isEmpty)
    }
}
