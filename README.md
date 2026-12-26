# FormaKit for iOS · LUMÉ

A SwiftUI storefront for a fictional skincare brand. Each product has two sizes, each with its own price, stock and SKU. The app carries the selected variant from search to checkout, even when the shopper closes and reopens the app with items in the bag.

<p align="center">
  <a href="Docs/Screenshots/home.png"><img src="Docs/Screenshots/home.png" width="24%" alt="LUMÉ home with a promo code and morning essentials"></a>
  <a href="Docs/Screenshots/catalog.png"><img src="Docs/Screenshots/catalog.png" width="24%" alt="Catalog with categories and sale prices"></a>
  <a href="Docs/Screenshots/product.png"><img src="Docs/Screenshots/product.png" width="24%" alt="Dew serum with the 30 ml size selected at €38"></a>
  <a href="Docs/Screenshots/bag.png"><img src="Docs/Screenshots/bag.png" width="24%" alt="Shopping bag with free pickup and a €38 order total"></a>
</p>

<p align="center"><em>Home · Catalog · Product details · Bag</em><br>Captured on the iPhone 17 Pro Max simulator in demo mode.</p>

**iOS 17+** · SwiftUI · Observation · Swift Package Manager · Swift Testing · XCUITest

## Run it

Open [Forma.xcodeproj](Forma.xcodeproj) in Xcode 16 or later, select the **Forma** scheme and an iPhone simulator, then press **⌘R**. The demo uses a bundled catalog and local product images. It requires no API keys, account or running server. English, Ukrainian and Russian are available.

### Try a variant that is out of stock

1. Open **Catalog** and search for `LUME-4-1`. Open its product page. The 30 ml Rose hand balm is sold out. The exact SKU search keeps that size selected.
2. Choose the 60 ml size, add it to the bag and reopen the app. Check that the bag still holds the 60 ml variant at €25.
3. Apply `LUME10` and choose pickup. The order total should be €22.50. Checkout uses fictional data and does not take payments.

## How the app is structured

| Layer | Responsibility | Start here |
| --- | --- | --- |
| ShopCore | Catalog validation, variants, monetary amounts in cents and delivery rules | [Commerce.swift](Modules/Sources/ShopCore/Commerce.swift) |
| StoreModel | Observable state, search, filters, cart persistence and order recovery | [Store.swift](Modules/Sources/StoreModel/Store.swift) |
| FormaDesign | Maps the brand palette, typography and corner radii to SwiftUI | [Theme.swift](Modules/Sources/FormaDesign/Theme.swift) |
| App | Composes the store, owns navigation and injects services into views | [Storefront.swift](App/Storefront.swift) |

**Why filter by variant?** A product can have one size on sale and a different size in stock. Matching those conditions independently would show an offer nobody could buy. [The matching code](Modules/Sources/StoreModel/Discovery.swift) evaluates all active constraints against each SKU before choosing the displayed offer. [The product view](App/ProductDetail.swift) starts with that same offer.

**What happens when a checkout response is lost?** In the optional remote flow, the store [records a pending request](Modules/Sources/StoreModel/CheckoutJournal.swift) before sending it. On recovery it can reconcile the request with the server using its original key. The public build runs in demo mode. A production backend and a payment provider are outside this sample.

## Verification

The standalone LUMÉ export passed two Swift Testing tests, one end-to-end UI test, a Release build for the simulator and a privacy manifest syntax check on an iPhone 17 Pro simulator running iOS 26.4 with Xcode 26.4.1. [The UI test](UITests/StoreFlowTests.swift) searches for an exact SKU, adds it to the bag and checks that an incomplete checkout cannot proceed.

```sh
python3 Scripts/check-project.py
bash Scripts/check-mac.sh
```

To run only the package tests, use `swift test --package-path Modules`.

## About this project

Built by [Kseniia Piskun](https://github.com/kseniia-pskn) as part of FormaKit, a configurable iOS storefront project. This repository contains the standalone LUMÉ app. Explore the [product catalog](Modules/Sources/ShopCore/Resources/lume.json) and [design tokens](Design/tokens.json). The generator, editor and other storefronts are maintained separately.
