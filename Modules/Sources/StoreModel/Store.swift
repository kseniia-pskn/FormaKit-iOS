import Foundation
import Observation
import ShopCore

public struct StoreConfiguration: Sendable {
  public let catalog: CatalogDocument
  public var brand: String { catalog.brand }
  public var products: [Product] { catalog.products }
  public var currency: Currency { catalog.currency }
  public let collections: [StoreCollection]
  let skuOwners: [String: String]
  public let priceLimits: [Int]
  public init(catalog: CatalogDocument) {
    self.catalog = catalog
    var owners: [String: String] = [:]
    for product in catalog.products {
      for variant in product.variants { owners[variant.sku.lowercased()] = product.id }
    }
    skuOwners = owners
    let byID = Dictionary(catalog.collections.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
    var members = byID.mapValues { $0.productIDs }
    for group in catalog.collections {
      var parent = group.parentID
      var seen: Set<String> = [group.id]
      while let id = parent, seen.insert(id).inserted, let ancestor = byID[id] {
        members[id, default: []].formUnion(group.productIDs)
        parent = ancestor.parentID
      }
    }
    collections = catalog.collections.compactMap { group -> StoreCollection? in
      guard let ids = members[group.id], !ids.isEmpty else { return nil }
      var titles = group.titles
      if let parent = group.parentID, let ancestor = byID[parent] {
        for language in group.titles.keys {
          titles[language] = ancestor.title(language: language) + " › " + group.title(language: language)
        }
      }
      return StoreCollection(id: group.id, titles: titles, productIDs: ids, parentID: group.parentID)
    }
    let prices = Set(catalog.products.flatMap { $0.variants.map(\.price) }).sorted()
    let step = max(1, (prices.count + 11) / 12)
    self.priceLimits = stride(from: step - 1, to: prices.count - 1, by: step).map { prices[$0] }
  }
}

@MainActor public protocol LocalStorage {
  func read() -> Data?
  func write(_ data: Data)
}
@MainActor public final class DefaultsStorage: LocalStorage {
  private let defaults: UserDefaults
  private let key: String
  public init(defaults: UserDefaults = .standard, key: String) {
    self.defaults = defaults
    self.key = key
  }
  public func read() -> Data? { defaults.data(forKey: key) }
  public func write(_ data: Data) { defaults.set(data, forKey: key) }
}

@MainActor @Observable public final class StoreViewModel {
  public private(set) var config: StoreConfiguration
  public var query = ""
  public var language = "en"
  public private(set) var promo = ""
  public var deliveryID: String?
  public var quote: OrderQuote { quote(for: deliveryID) }
  public func quote(for id: String?) -> OrderQuote {
    OrderQuote(cart: cart, commerce: config.catalog.commerce, code: promo, deliveryID: id)
  }
  public func applyPromo(_ code: String) {
    promo = String(code.prefix(120)).trimmingCharacters(in: .whitespacesAndNewlines).uppercased()
  }
  public var showHome: Bool { query.isEmpty && filters == CatalogFilter() }
  public var homeSections: [HomeSection] { showHome ? config.catalog.commerce?.home ?? [] : [] }
  public func displayOffer(for product: Product) -> ProductVariant? { filters.offer(for: product, query: query) }

  public var contact = ""
  public var city = ""
  public private(set) var cart = Cart()
  public var filters = CatalogFilter()
  public private(set) var favorites = Set<String>()
  public private(set) var adjustedCart = false
  public private(set) var isLoading = false
  public private(set) var loadFailed = false
  private var storage: any LocalStorage
  private var favoriteStorage: (any LocalStorage)?
  private let source: (any CatalogSource)?
  private var pendingRestore: [StoredLine]?
  private var pendingFavorites: Set<String> = []
  private var hasCatalog: Bool

  public init(
    config: StoreConfiguration, storage: any LocalStorage,
    favoriteStorage: (any LocalStorage)? = nil, source: (any CatalogSource)? = nil,
    initialLoadFailed: Bool = false, journalURL: URL? = nil
  ) {
    self.journal = CheckoutJournal(file: journalURL)
    self.config = config
    self.storage = storage
    self.favoriteStorage = favoriteStorage
    self.source = source
    self.loadFailed = initialLoadFailed
    self.hasCatalog = !initialLoadFailed
    if let data = favoriteStorage?.read() {
      if let ids = try? JSONDecoder().decode(Set<String>.self, from: data) {
        pendingFavorites = ids
      } else if config.catalog.storeID == "forma",
        let ids = try? JSONDecoder().decode(Set<Int>.self, from: data)
      {
        pendingFavorites = Set(ids.map(String.init))
      }
    }
    if let data = storage.read() {
      pendingRestore = try? CartPersistence.decode(
        data, allowLegacy: config.catalog.storeID == "forma")
    }
    // A failed initial load must never erase an existing persisted cart.
    if hasCatalog { restorePending() }
  }

  private func restorePending() {
    if let refs = pendingRestore {
      let restored = CartPersistence.restore(refs, products: config.products)
      cart = restored.cart
      adjustedCart = restored.adjusted
      pendingRestore = nil
      save()
    }
    favorites = pendingFavorites.intersection(config.products.map(\.id))
    saveFavorites()
    pendingFavorites = []
  }
  public var items: [Product] {
    filters.apply(to: config, query: query, favorites: favorites, language: language)
  }
  public func product(_ id: String) -> Product? { config.products.first { $0.id == id } }
  public func resetCatalog() {
    filters = CatalogFilter()
    query = ""
  }
  public func toggleFavorite(_ id: String) {
    guard product(id) != nil else { return }
    if !favorites.insert(id).inserted { favorites.remove(id) }
    saveFavorites()
  }
  public func related(to product: Product) -> [Product] {
    let groups = config.collections.filter { $0.productIDs.contains(product.id) }
    return config.products.filter { other in
      other.id != product.id && groups.contains { $0.productIDs.contains(other.id) }
    }
  }
  public func quantity(productID: String, variantID: String) -> Int {
    cart.quantity(CartKey(productID: productID, variantID: variantID))
  }
  @discardableResult public func add(productID: String, variantID: String) -> Bool {
    guard let current = product(productID), cart.add(current, variantID: variantID) else {
      return false
    }
    save()
    return true
  }
  public func change(_ id: CartKey, by amount: Int) {
    if cart.change(id, by: amount) { save() }
  }
  public func dismissAdjustment() { adjustedCart = false }
  private func save() {
    if let data = try? CartPersistence.encode(cart) { storage.write(data) }
  }
  private func saveFavorites() {
    if let data = try? JSONEncoder().encode(favorites.sorted()) { favoriteStorage?.write(data) }
  }
  /// Refreshing reconciles the cart to authoritative variant prices and stock.
  /// Network or validation failures preserve the last usable catalog and cart.
  public func refresh() async {
    guard let source, !isLoading, !submitting else { return }
    isLoading = true
    defer { isLoading = false }
    do {
      let doc = try await source.fetch().validated()
      try Task.checkCancellation()
      guard doc.storeID == config.catalog.storeID, doc.currency == config.currency else {
        throw CatalogError.incompatibleStore
      }
      guard !submitting else { return }
      let previous = hasCatalog ? cart : nil
      let refs = hasCatalog ? cart.references : pendingRestore ?? []
      let saved = hasCatalog ? favorites : pendingFavorites
      config = StoreConfiguration(catalog: doc)
      if !(doc.commerce?.delivery.contains { $0.id == deliveryID } ?? false) { deliveryID = nil }
      let facets = config.facets
      for (key, values) in filters.attributes {
        let possible = Set(facets.first { $0.id == key }?.options.map { $0.localized() } ?? [])
        let retained = values.intersection(possible)
        filters.attributes[key] = retained.isEmpty ? nil : retained
      }
      pendingRestore = refs
      pendingFavorites = saved
      hasCatalog = true
      loadFailed = false
      restorePending()
      if let previous {
        let changedPrices = previous.lines.contains { old in
          cart.lines.first(where: { $0.id == old.id })?.variant.price != old.variant.price
        }
        adjustedCart = adjustedCart || changedPrices
      }
      if !config.collections.contains(where: { $0.id == filters.collectionID }) {
        filters.collectionID = nil
      }
      if let max = filters.maxCents, !config.priceLimits.contains(max) { filters.maxCents = nil }
    } catch is CancellationError {
      return
    } catch { loadFailed = true }
  }
  public private(set) var submitting = false
  private let journal: CheckoutJournal
  public var email = ""
  public private(set) var unresolved = false
  public func checkPending() {
    do { unresolved = try journal.read() != nil } catch { unresolved = true }
  }
  public var validEmail: Bool {
    email.count <= 100 && email.range(of: #"^[^@\s]+@[^@\s]+\.[^@\s]+$"#, options: .regularExpression) != nil
  }
  public private(set) var recentIDs: [String] = []
  public var recentProducts: [Product] { recentIDs.compactMap { product($0) } }
  public func viewed(_ id: String) {
    guard product(id) != nil else { return }
    recentIDs = Array(([id] + recentIDs.filter { $0 != id }).prefix(8))
  }
  public func openCollection(_ id: String? = nil) {
    resetCatalog()
    if config.collections.contains(where: { $0.id == id }) { filters.collectionID = id }
  }
  public func snapshot(using center: CustomerCenter) -> AccountSnapshot? {
    guard hasCatalog, var profile = center.current, profile.id == memberID,
      center.storeID == config.catalog.storeID
    else { return nil }
    profile.orders = []
    return AccountSnapshot(
      storeID: center.storeID, customer: profile, cart: cart.references, favorites: favorites)
  }
  func canRestoreCloudProfile(using center: CustomerCenter) -> Bool {
    guard let customer = center.current else { return false }
    return center.createdLocalProfile && cart.count == 0 && favorites.isEmpty
      && customer.orders.isEmpty
      && customer.addresses.isEmpty && customer.settings == NotificationSettings()
  }
  func restoreSnapshot(_ state: AccountSnapshot, using center: CustomerCenter) throws {
    guard !submitting, let memberID, memberID == center.current?.id,
      state.customer.orders.allSatisfy({ $0.currency == config.currency })
    else { throw ServiceProblem.conflict }
    try state.validate(store: config.catalog.storeID, user: memberID)
    var profile = state.customer
    profile.orders = center.current?.orders ?? []
    try center.replaceCurrent(profile)
    pendingRestore = state.cart
    pendingFavorites = state.favorites
    restorePending()
  }
  private func requestPayload() -> OrderRequest {
    OrderRequest(
      catalog: config.catalog, cart: cart, quote: quote, name: contact, city: city,
      street: requiresStreet ? street : nil, email: email)
  }
  /// Retry the same intent with the same key. Never automatically queue a purchase while offline.
  @discardableResult public func submit(using center: CustomerCenter, remote: any OrderRemote)
    async throws -> Purchase
  {
    guard !submitting, valid, confirmation == nil, center.storeID == config.catalog.storeID,
      guestCheckout || (memberID != nil && center.current?.id == memberID)
    else { throw CustomerError.invalid }
    let input = requestPayload()
    let user = guestCheckout ? nil : memberID
    guard validEmail else { throw CustomerError.invalid }
    let pending: PendingCheckout
    let existing = try journal.read()
    if let existing {
      guard existing.owner == user, existing.request == input else {
        unresolved = true
        throw ServiceProblem.conflict
      }
      pending = existing
    } else {
      pending = PendingCheckout(key: UUID(), owner: user, request: input,
        purchase: Purchase(cart: cart, catalog: config.catalog, quote: quote))
      try journal.write(pending)
    }
    unresolved = true
    submitting = true
    defer { submitting = false }
    if existing != nil, let recovery = remote as? any CheckoutRecovery,
      let accepted = try await recovery.resolve(user: user, key: pending.key, closeIfMissing: false)
    {
      return try confirm(accepted, pending, center)
    }
    let accepted = try await remote.submit(input, user: user, key: pending.key)
    return try confirm(accepted, pending, center)
  }

  /// Resolve only. A missing server record is fenced against delayed requests.
  public func recover(using center: CustomerCenter, remote: any CheckoutRecovery) async throws -> Purchase? {
    guard !submitting, let pending = try journal.read() else { return nil }
    guard pending.request.storeID == config.catalog.storeID,
      pending.owner == nil || (pending.owner == memberID && pending.owner == center.current?.id)
    else { throw ServiceProblem.unauthorized }
    submitting = true
    defer { submitting = false }
    if let accepted = try await remote.resolve(user: pending.owner, key: pending.key, closeIfMissing: true) {
      return try confirm(accepted, pending, center)
    }
    try journal.clear()
    unresolved = false
    return nil
  }

  private func confirm(_ ack: OrderAcceptance, _ pending: PendingCheckout, _ center: CustomerCenter)
    throws -> Purchase
  {
    let request = pending.request
    guard ack.total == request.expectedTotal, ack.currency == request.currency,
      ack.storeID == request.storeID, ack.storeID == config.catalog.storeID,
      pending.purchase.total == ack.total, center.storeID == ack.storeID
    else { throw ServiceProblem.badResponse }
    let order = pending.purchase.confirmed(as: ack.id)
    if let user = pending.owner {
      guard user == memberID, user == center.current?.id else { throw ServiceProblem.unauthorized }
      try center.record(order)
    }
    if cart.references == request.lines {
      cart = Cart()
      save()
      promo = ""
      deliveryID = nil
      adjustedCart = false
      reorderNotice = nil
    } else { adjustedCart = true }
    try journal.clear()
    unresolved = false
    confirmation = order
    clearDetails()
    return order
  }

  public var street = ""
  public private(set) var guestCheckout = true
  public private(set) var confirmation: Purchase?
  public private(set) var reorderNotice: ReorderResult?
  private var memberID: String?

  /// Move a guest basket into the chosen profile. Signing out restores the empty guest basket.
  public func changeCustomer(
    to id: String?, storage newStorage: any LocalStorage,
    favorites newFavorites: any LocalStorage
  ) {
    guard memberID != id else { return }
    let merging = memberID == nil && id != nil && hasCatalog
    let transfer = merging ? (pendingRestore ?? cart.references) : []
    let stars = merging ? favorites.union(pendingFavorites) : []
    let stored =
      newStorage.read().flatMap {
        try? CartPersistence.decode($0, allowLegacy: id == nil && config.catalog.storeID == "forma")
      } ?? []
    let saved: Set<String> =
      newFavorites.read().flatMap { data -> Set<String>? in
        if let ids = try? JSONDecoder().decode(Set<String>.self, from: data) { return ids }
        if id == nil && config.catalog.storeID == "forma",
          let ids = try? JSONDecoder().decode(Set<Int>.self, from: data)
        {
          return Set(ids.map(String.init))
        }
        return nil
      } ?? []
    let oldStorage = storage
    let oldStars = favoriteStorage
    recentIDs = []
    memberID = id
    storage = newStorage
    favoriteStorage = newFavorites
    cart = Cart()
    favorites = []
    pendingRestore = stored + transfer
    pendingFavorites = saved.union(stars)
    if hasCatalog { restorePending() }
    if merging {
      if let data = try? CartPersistence.encode(Cart()) { oldStorage.write(data) }
      oldStars?.write(Data("[]".utf8))
    }
    guestCheckout = true
    if !merging {
      promo = ""
      deliveryID = nil
    }
    clearDetails()
    confirmation = nil
    reorderNotice = nil
    resetCatalog()
  }

  public func prepareCheckout(profile: Customer?) {
    clearDetails()
    confirmation = nil
    guestCheckout = profile == nil
    if let profile {
      contact = profile.name
      if let address = profile.primary { useAddress(address) }
    }
  }
  public func useAddress(_ address: Address) {
    city = address.city
    street = requiresStreet ? address.street : ""
  }
  public var requiresStreet: Bool { quote.delivery?.requiresAddress == true }

  /// Local simulation only. A failed account write leaves the cart intact.
  @discardableResult public func completeDemo(using center: CustomerCenter) throws -> Purchase {
    guard !submitting else { throw CustomerError.unavailable }
    return try finalize(using: center, orderID: UUID())
  }
  private func finalize(using center: CustomerCenter, orderID: UUID) throws -> Purchase {
    guard valid, confirmation == nil, center.storeID == config.catalog.storeID else {
      throw CustomerError.invalid
    }
    let purchase = Purchase(cart: cart, catalog: config.catalog, quote: quote, orderID: orderID)
    if !guestCheckout {
      guard let memberID, center.current?.id == memberID else { throw CustomerError.unavailable }
      try center.record(purchase)
    }
    confirmation = purchase
    cart = Cart()
    save()
    promo = ""
    deliveryID = nil
    adjustedCart = false
    reorderNotice = nil
    clearDetails()
    return purchase
  }

  /// Never restore a historical price, coupon, address or shipping method.
  @discardableResult public func reorder(_ order: Purchase) -> ReorderResult {
    var result = ReorderResult()
    for line in order.lines {
      guard order.storeID == config.catalog.storeID, order.currency == config.currency,
        let product = product(line.id.productID),
        let variant = product.variant(line.id.variantID), variant.sku == line.sku,
        line.count > 0, line.count <= 99
      else {
        result.skipped += max(0, min(99, line.count))
        continue
      }
      let before = cart.quantity(line.id)
      cart.add(product, variantID: variant.id, quantity: line.count)
      let added = cart.quantity(line.id) - before
      result.added += added
      result.skipped += line.count - added
      if added > 0 && line.price != variant.price { result.repriced = true }
    }
    if result.added > 0 { save() }
    reorderNotice = result
    return result
  }
  public func clearNotice() { reorderNotice = nil }

  public var valid: Bool {
    cart.count > 0
      && (requiresStreet ? [contact, city, street] : [contact, city]).allSatisfy {
        !$0.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty && $0.count <= 100
      }
  }
  public func message(note: String, language: String = "en") -> String {
    let customer = (requiresStreet ? [contact, city, street] : [contact, city]).map {
      $0.trimmingCharacters(in: .whitespacesAndNewlines)
    }
    let price = config.currency.format
    let q = quote
    var lines = [config.brand, customer.joined(separator: " · "), email, ""]
    lines += cart.lines.map { line in
      line.product.title.localized(language) + " · " + line.variant.label(language) + " × "
        + String(line.count) + " — " + price(line.subtotal)
    }
    if q.discount > 0 { lines.append(q.code + " −" + price(q.discount)) }
    if let delivery = q.delivery {
      lines.append(
        delivery.title.localized(language) + " · " + delivery.estimate.localized(language) + " — "
          + price(q.shipping))
    }
    lines.append(config.currency.rawValue + " · " + price(q.total))
    lines.append(note)
    return lines.joined(separator: "\n")
  }
  public func draft(note: String, language: String = "en") -> URL? {
    guard valid, let recipient = config.catalog.orders else { return nil }
    return emailDraft(
      recipient: recipient, body: message(note: note, language: language),
      subject: config.brand + " order")
  }
  public func clearDetails() {
    email = ""
    contact = ""
    city = ""
    street = ""
  }
}

public struct ReorderResult: Equatable, Sendable {
  public fileprivate(set) var added = 0
  public fileprivate(set) var skipped = 0
  public fileprivate(set) var repriced = false
}
