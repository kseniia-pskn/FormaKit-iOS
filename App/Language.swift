import Foundation

enum CopyKey: String, CaseIterable {
  case style, bag, shipping, prints, search, emptySearch, material, size, add, emptyBag, checkout,
    browse, checkoutTitle, name, city, review, summary, mail, failed, demo, share, home, clear,
    increase, decrease, remove, language, limit, detailsHint, edition, price, back, all, save,
    unsave, saved, noSaved, reset, basePrice, anyPrice, sort, featured, cheapest, priciest, related,
    fromPrice, oldPrice, variants, inStock, soldOut, gallery, selectedOptions, description, specs,
    cartAdjusted, dismissNotice, loadFailed, retry, unavailable,
    filters, stockOnly, saleOnly, biggestDiscount, alphabetical, done, clearFilters, coupon, apply,
    applied, unknownCode, minimum, delivery, merchandise, total, free, freeFrom, paymentNote,
    useCode, viewProduct, catalog, results,
    account, demoAccount, register, login, logout, handle, handleHint, invalid, exists, missing,
    storageError, profile, applyChanges, addresses, newAddress, addressName, street, primary,
    makePrimary, editAddress, orders, noOrders, notifications, orderUpdates, offers,
    localPreferences, guest, useProfile, guestHint, placeDemo, confirmed, received, preparing,
    dispatched, delivered, collected, advance, repeatOrder, addedUnits, skippedUnits, priceChanged,
    cancel, deleteAddress, savedChanges, moveBag, demoOnly, webLocal,
    homeTab, shopTab, collections, explore, recent, saleShelf, offlineCopy, configuration, syncNow,
    syncOK, syncPending, syncConflict, keepLocal, keepServer, submitOrder, accepted, checkOrder,
    uncertain, networkNote, devNote, email, password, cloudRegister, authFailed, loading,
    resolveOrder, notPlaced, signInAgain, dueOnReceipt, refreshOrders, deleteAccount, deleteWarning
}

enum Language: String, CaseIterable {
  case english = "en"
  case ukrainian = "uk"
  case russian = "ru"
  var label: String { rawValue == "uk" ? "UA" : rawValue.uppercased() }
  var nativeName: String {
    switch self {
    case .english: return "English"
    case .ukrainian: return "Українська"
    case .russian: return "Русский"
    }
  }
  func callAsFunction(_ key: CopyKey) -> String {
    let resource = Bundle.main.path(forResource: rawValue, ofType: "lproj")
    let localized = resource.flatMap { Bundle(path: $0) } ?? Bundle.main
    return localized.localizedString(forKey: key.rawValue, value: nil, table: "Localizable")
  }
}
