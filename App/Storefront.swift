import FormaDesign
import ShopCore
import StoreModel
import SwiftUI
import UIKit

// The app owns the environment. No feature reaches into UserDefaults for customer data.
@main
@MainActor struct FormaApp: App {
  @State private var model: StoreViewModel
  @State private var customer = CustomerServices.center()

  @State private var driver = SyncDriver(remote: Runtime.backend)

  init() {
    let tests = ProcessInfo.processInfo.arguments.contains("-uiTesting")
    let document = Runtime.initialCatalog()
    let config = StoreConfiguration(catalog: document ?? Brand.active.fallback)
    let defaults = UserDefaults.standard
    if !tests, defaults.string(forKey: "locale.v2") == nil,
      let old = defaults.string(forKey: "language"),
      let language = Language.allCases.first(where: { $0.label == old })
    {
      defaults.set(language.rawValue, forKey: "locale.v2")
    }
    let cartKey = CustomerServices.root
    let favoritesKey = cartKey + ".favorites"
    if tests {
      defaults.removeObject(forKey: cartKey)
      defaults.removeObject(forKey: favoritesKey)
    }
    _model = State(
      initialValue: StoreViewModel(
        config: config, storage: DefaultsStorage(key: cartKey),
        favoriteStorage: DefaultsStorage(key: favoritesKey), source: Runtime.source,
        initialLoadFailed: document == nil,
        journalURL: Runtime.demo ? nil : URL.applicationSupportDirectory
          .appendingPathComponent("PendingOrders", isDirectory: true)
          .appendingPathComponent(Runtime.namespace + "intent.json")))
  }

  var body: some Scene {
    WindowGroup {
      if Brand.active.storeID == "unconfigured" || (!Runtime.demo && Runtime.backend == nil) {
        ContentUnavailableView(Brand.active.language(.configuration), systemImage: "gearshape")
      } else {
        Storefront().environment(model).environment(customer).environment(driver)
      }
    }
  }
}

enum Page: Hashable {
  case item(String)
  case bag, checkout, summary, confirmation
}

struct Storefront: View {
  @AppStorage(Brand.active.styleKey) private var preset = Brand.active.theme
  private var theme: Theme {
    let selected = Brand.active.allowsThemePicker ? preset : Brand.active.theme
    return Theme(selected, tokens: Brand.active.tokens(for: selected), design: store.config.catalog.design)
  }
  @State private var showingIntro = !ProcessInfo.processInfo.arguments.contains("-uiTesting")
  @AppStorage("locale.v2") private var language = Brand.active.language
  @State private var path: [Page] = []
  @Environment(StoreViewModel.self) private var store
  @Environment(CustomerCenter.self) private var customer
  @State private var accountOpen = false

  @State private var tab: ShopTab = .home
  @Environment(SyncDriver.self) private var driver
  @Environment(\.scenePhase) private var scenePhase

  private func open(_ next: ShopTab) {
    if next == .bag {
      path = [.bag]
      return
    }
    path = []
    store.openCollection()
    store.filters.favoritesOnly = next == .saved
    tab = next
  }
  private func synchronize() {
    guard driver.remote != nil else { return }
    Task { await driver.sync(store: store, center: customer) }
  }

  var body: some View {
    NavigationStack(path: $path) {
      Group {
        if tab == .home {
          Landing(l: language, theme: theme, select: { path.append(.item($0.id)) }) {
            collection, sale in
            store.openCollection(collection)
            store.filters.saleOnly = sale
            tab = .catalog
          }
        } else {
          Catalog(theme: theme, l: language) { path.append(.item($0.id)) }
        }
      }.safeAreaInset(edge: .bottom, spacing: 0) {
        ShopBar(l: language, theme: theme, tab: tab, open: open)
      }.onChange(of: store.filters.favoritesOnly) { _, enabled in
        if tab != .home { tab = enabled ? .saved : .catalog }
      }
      .toolbar {
        ToolbarItem(placement: .topBarLeading) {
          BrandMark(design: store.config.catalog.design, name: store.config.brand, large: false)
        }
        ToolbarItemGroup(placement: .topBarTrailing) {
          if Brand.active.allowsThemePicker {
            Menu {
              Picker(language(.style), selection: $preset) {
                ForEach(ThemePreset.allCases, id: \.self) { item in
                  Text(item.rawValue).tag(item)
                }
              }
            } label: {
              Image(systemName: "paintpalette")
            }
            .accessibilityLabel(language(.style))
            .accessibilityValue(preset.rawValue)
            .accessibilityIdentifier("themes")
          }
          Menu {
            ForEach(Language.allCases, id: \.self) { lang in
              Button(lang.nativeName) { language = lang }
            }
          } label: {
            Text(language.label)
          }
          .accessibilityLabel(language(.language))
          .accessibilityValue(language.nativeName)
          .accessibilityIdentifier("languages")
          if Runtime.accounts {
            Button {
              accountOpen = true
            } label: {
              Image(
                systemName: customer.current == nil
                  ? "person.crop.circle" : "person.crop.circle.fill")
            }.accessibilityLabel(language(.account)).accessibilityIdentifier("account")
          }
          Button {
            path.append(.bag)
          } label: {
            HStack(spacing: 4) {
              Image(systemName: "bag")
              Text(String(store.cart.count))
            }
          }.accessibilityLabel(language(.bag)).accessibilityValue(String(store.cart.count))
            .accessibilityIdentifier("bag")
        }
      }
      .navigationDestination(for: Page.self) { page in
        switch page {
        case .item(let id):
          if let product = store.product(id) {
            ProductDetail(product: product, theme: theme, l: language) { path = [.bag] }
              .id(id).onAppear { store.viewed(id) }
          } else {
            ContentUnavailableView(language(.unavailable), systemImage: "shippingbox")
          }
        case .bag:
          Bag(
            recovered: { path = [.confirmation] }, theme: theme, l: language, browse: { open(.catalog) },
            checkout: {
              store.prepareCheckout(profile: customer.current)
              path.append(.checkout)
            }
          )
        case .checkout:
          Checkout(theme: theme, l: language) { path.append(.summary) }
        case .summary:
          Summary(theme: theme, l: language, confirmed: { path = [.confirmation] }) {
            store.clearDetails()
            open(.home)
          }
        case .confirmation:
          ScrollView {
            VStack(alignment: .leading, spacing: 18) {
              Text(language(Runtime.demo ? .confirmed : .accepted)).font(theme.heading)
                .accessibilityIdentifier("confirmed")
              if let order = store.confirmation {
                PurchaseDetails(order: order, l: language, theme: theme)
              }
              Button(language(.home)) { open(.home) }.accessibilityIdentifier("finished")
            }.padding()
          }.background(theme.paper)
        }
      }
    }
    .sheet(isPresented: $accountOpen) {
      AccountPanel(l: language, theme: theme) {
        accountOpen = false
        path = [.bag]
      }
    }
    .onChange(of: language, initial: true) { _, newValue in store.language = newValue.rawValue }
    .task { if !Runtime.demo || store.loadFailed { await store.refresh() } }
    .onChange(of: store.snapshot(using: customer), initial: true) { _, _ in synchronize() }
    .onChange(of: scenePhase) { _, phase in if phase == .active { synchronize() } }
    .tint(theme.accent)
    .foregroundStyle(theme.ink)
    .overlay {
      if showingIntro, let design = store.config.catalog.design, design.splash {
        ZStack {
          theme.paper.ignoresSafeArea()
          BrandMark(design: design, name: store.config.brand, large: true).padding(28)
        }.foregroundStyle(theme.ink).allowsHitTesting(false)
      }
    }
    .task {
      guard showingIntro else { return }
      try? await Task.sleep(for: .milliseconds(900))
      showingIntro = false
    }
    .preferredColorScheme(theme.dark ? .dark : .light)
    .environment(\.locale, Locale(identifier: language.rawValue))
  }
}

private struct BrandMark: View {
  let design: StoreDesign?
  let name: String
  let large: Bool

  var body: some View {
    let label = design?.wordmark ?? name
    if let value = design?.logoPNG, let bytes = Data(base64Encoded: value),
      let logo = UIImage(data: bytes)
    {
      Image(uiImage: logo).resizable().scaledToFit()
        .frame(maxWidth: large ? 240 : 96, maxHeight: large ? 144 : 32)
        .accessibilityLabel(label)
    } else {
      Text(label).font(large ? .largeTitle.bold() : .headline)
        .tracking(large ? 5 : 2).lineLimit(1).minimumScaleFactor(0.55)
    }
  }
}
