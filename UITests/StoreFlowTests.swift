import XCTest

final class StoreFlowTests: XCTestCase {
  @MainActor func testCatalog() {
    let app = XCUIApplication()
    app.launchArguments = ["-uiTesting"]
    app.launch()
    let catalog = app.buttons["tab.catalog"]
    XCTAssertTrue(catalog.waitForExistence(timeout: 8))
    catalog.tap()
    XCTAssertTrue(app.textFields["search"].waitForExistence(timeout: 5))
    let search = app.textFields["search"]
    search.tap()
    search.typeText("LUME-1-1")
    let product = app.buttons["product.lume-0"]
    XCTAssertTrue(product.waitForExistence(timeout: 5))
    product.tap()
    let add = app.buttons["add"]
    XCTAssertTrue(add.waitForExistence(timeout: 5))
    for _ in 0..<6 where !add.isHittable { app.swipeUp() }
    add.tap()
    let checkout = app.buttons["checkout"]
    XCTAssertTrue(checkout.waitForExistence(timeout: 5))
    for _ in 0..<5 where !checkout.isHittable { app.swipeUp() }
    checkout.tap()
    XCTAssertTrue(app.textFields["name"].waitForExistence(timeout: 5))
    XCTAssertFalse(app.buttons["review"].isEnabled)
  }
}
