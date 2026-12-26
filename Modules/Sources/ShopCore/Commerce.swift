import Foundation

public struct HomeSection: Codable, Identifiable, Sendable {
  public enum Kind: String, Codable, Sendable { case banner, shelf }
  public let id: String
  public let kind: Kind
  public let title: LocalizedCopy
  public let subtitle: LocalizedCopy?
  public let productIDs: [String]
  public let code: String?
}

public struct Coupon: Codable, Identifiable, Sendable {
  public var id: String { code }
  public let code: String
  public let minimum: Int
  public let percent: Int?
  public let amount: Int?

  public func savings(on subtotal: Int) -> Int {
    guard subtotal > 0, subtotal >= minimum else { return 0 }
    if let percent {
      // Round half up to the nearest minor unit, without multiplying the whole total.
      return subtotal / 100 * percent + (subtotal % 100 * percent + 50) / 100
    }
    return min(subtotal, amount ?? 0)
  }
}

public struct DeliveryOption: Codable, Identifiable, Sendable {
  public let id: String
  public let title: LocalizedCopy
  public let estimate: LocalizedCopy
  public let requiresAddress: Bool?
  public let fee: Int
  public let freeFrom: Int?
}

public struct Commerce: Codable, Sendable {
  public let home: [HomeSection]
  public let layout: [HomeBlock]?
  public let tabs: [ShopTab]?
  public let coupons: [Coupon]
  public let delivery: [DeliveryOption]

  func validate(productIDs: Set<String>) throws {
    try validateLayout(productIDs: productIDs)
    func validID(_ id: String) -> Bool { CatalogDocument.idValid(id) }
    func unique(_ ids: [String]) -> Bool { Set(ids).count == ids.count && ids.allSatisfy(validID) }
    guard unique(coupons.map(\.code)), unique(home.map(\.id)), unique(delivery.map(\.id))
    else { throw CatalogError.invalid("Commerce IDs") }
    let money = 0...100_000_000
    for c in coupons {
      guard c.code.uppercased() == c.code, money.contains(c.minimum),
        (c.percent == nil) != (c.amount == nil),
        c.percent.map({ (1...100).contains($0) }) ?? true,
        c.amount.map({ (1...100_000_000).contains($0) }) ?? true
      else { throw CatalogError.invalid("Coupon " + c.code) }
    }
    for d in delivery {
      guard !d.title.localized().isEmpty, !d.estimate.localized().isEmpty,
        money.contains(d.fee), d.freeFrom.map({ money.contains($0) }) ?? true
      else { throw CatalogError.invalid("Delivery " + d.id) }
    }
    for section in home {
      guard !section.title.localized().isEmpty, !section.productIDs.isEmpty,
        unique(section.productIDs), Set(section.productIDs).isSubset(of: productIDs),
        section.kind != .banner || section.productIDs.count == 1,
        section.code.map({ code in section.kind == .banner && coupons.contains { $0.code == code } }
        ) ?? true
      else { throw CatalogError.invalid("Section " + section.id) }
    }
  }
}

public enum CouponState: Equatable, Sendable {
  case none, unknown
  case minimum(Int)
  case applied
}

/// All totals use a single store currency. Shipping thresholds use the discounted subtotal.
public struct OrderQuote: Sendable {
  public let subtotal: Int
  public let code: String
  public let couponState: CouponState
  public let discount: Int
  public let delivery: DeliveryOption?
  public let shipping: Int
  public var total: Int { subtotal - discount + shipping }

  public init(cart: Cart, commerce: Commerce?, code: String, deliveryID: String?) {
    let subtotal = cart.total
    self.subtotal = subtotal
    let key = code.trimmingCharacters(in: .whitespacesAndNewlines).uppercased()
    self.code = key
    let coupon = commerce?.coupons.first { $0.code == key }
    if key.isEmpty {
      couponState = .none
    } else if let coupon {
      couponState = subtotal < coupon.minimum ? .minimum(coupon.minimum) : .applied
    } else {
      couponState = .unknown
    }
    let saving = coupon?.savings(on: subtotal) ?? 0
    discount = saving
    let option = commerce?.delivery.first { $0.id == deliveryID } ?? commerce?.delivery.first
    delivery = option
    if let option, cart.count > 0, !(option.freeFrom.map { subtotal - saving >= $0 } ?? false) {
      shipping = option.fee
    } else {
      shipping = 0
    }
  }
}
