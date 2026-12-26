import FormaDesign
import ShopCore
import StoreModel
import SwiftUI

struct Bag: View {
  let recovered: () -> Void
  @Environment(CustomerCenter.self) private var center
  @State private var recoveryNote = ""
  let theme: Theme
  let l: Language
  let browse: () -> Void
  let checkout: () -> Void
  @Environment(StoreViewModel.self) private var store
  @Environment(\.dynamicTypeSize) private var typeSize

  var body: some View {
    ScrollView {
      VStack(alignment: .leading, spacing: 20) {
        Text(l(.bag)).font(theme.heading).accessibilityAddTraits(.isHeader)
        if store.unresolved, let remote = Runtime.backend {
          Text(l(.uncertain))
          Button(l(.resolveOrder)) {
            Task {
              do {
                if try await store.recover(using: center, remote: remote) != nil { recovered() }
                else { recoveryNote = l(.notPlaced) }
              } catch ServiceProblem.unauthorized { recoveryNote = l(.signInAgain) }
              catch { recoveryNote = l(.uncertain) }
            }
          }.disabled(store.submitting)
        }
        if !recoveryNote.isEmpty { Text(recoveryNote) }
        if let result = store.reorderNotice {
          VStack(alignment: .leading, spacing: 6) {
            Text(l(.addedUnits) + " · " + String(result.added))
            if result.skipped > 0 { Text(l(.skippedUnits) + " · " + String(result.skipped)) }
            if result.repriced { Text(l(.priceChanged)) }
            Button(l(.dismissNotice)) { store.clearNotice() }
          }.font(.footnote)
        }
        if store.adjustedCart {
          Text(l(.cartAdjusted)).font(.footnote).accessibilityIdentifier("cartAdjusted")
          Button(l(.dismissNotice)) { store.dismissAdjustment() }
        }
        if store.cart.lines.isEmpty {
          Text(l(.emptyBag)).accessibilityIdentifier("emptyBag")
        }
        ForEach(store.cart.lines) { line in
          row(line)
          Divider()
        }
        if store.cart.count > 0 {
          OrderPricing(l: l, theme: theme, editable: true)
          PrimaryAction(
            l(.checkout) + " · " + store.config.currency.format(store.quote.total), theme: theme,
            action: checkout
          )
          .accessibilityIdentifier("checkout")
        }
        Button(l(.browse), action: browse).frame(minHeight: 44)
      }.frame(maxWidth: .infinity, alignment: .leading).padding(20)
    }.background(theme.paper)
      .onAppear { store.checkPending() }
      .refreshable { if !Runtime.demo { await store.refresh() } }
  }

  private func row(_ line: CartLine) -> some View {
    let layout =
      typeSize.isAccessibilitySize
      ? AnyLayout(VStackLayout(alignment: .leading, spacing: 12))
      : AnyLayout(HStackLayout(spacing: 16))
    let item = line.product.title.localized(l.rawValue) + ", " + line.variant.label(l.rawValue)
    return layout {
      ProductImage(source: line.image, theme: theme).frame(width: 80)
      VStack(alignment: .leading, spacing: 6) {
        Text(line.product.title.localized(l.rawValue)).bold()
        Text(line.variant.label(l.rawValue)).font(.caption)
        HStack {
          Button {
            store.change(line.id, by: -1)
          } label: {
            Image(systemName: line.count == 1 ? "trash" : "minus").frame(width: 44, height: 44)
          }.accessibilityLabel(l(line.count == 1 ? .remove : .decrease) + ", " + item)
            .accessibilityIdentifier("minus." + line.id.productID + "." + line.id.variantID)
          Text(String(line.count)).monospacedDigit()
          Button {
            store.change(line.id, by: 1)
          } label: {
            Image(systemName: "plus").frame(width: 44, height: 44)
          }.disabled(line.count >= line.variant.orderLimit).accessibilityLabel(
            l(.increase) + ", " + item
          )
          .accessibilityIdentifier("plus." + line.id.productID + "." + line.id.variantID)
        }
        Text(store.config.currency.format(line.subtotal)).bold()
      }
    }
  }
}

struct Checkout: View {
  let theme: Theme
  let l: Language
  let review: () -> Void
  @Environment(StoreViewModel.self) private var store
  @Environment(CustomerCenter.self) private var center
  @State private var loginOpen = false
  enum Field { case name, city, street }
  @FocusState private var field: Field?

  var body: some View {
    @Bindable var model = store
    ScrollView {
      VStack(alignment: .leading, spacing: 20) {
        Text(l(.checkoutTitle)).font(theme.heading).accessibilityAddTraits(.isHeader)
        if let profile = center.current {
          Toggle(
            l(.useProfile),
            isOn: Binding(
              get: { !store.guestCheckout },
              set: { store.prepareCheckout(profile: $0 ? profile : nil) }
            ))
          if !store.guestCheckout && !profile.addresses.isEmpty {
            Menu(l(.addresses)) {
              ForEach(profile.addresses) { address in
                Button(address.label + " · " + address.city) { store.useAddress(address) }
              }
            }
          }
        } else if Runtime.accounts {
          Button(l(.login)) { loginOpen = true }.accessibilityIdentifier("checkoutLogin")
        }
        if store.guestCheckout {
          Text(l(.guest)).font(.headline)
          Text(l(.guestHint)).font(.footnote)
        }
        Text(l(Runtime.demo ? .detailsHint : Runtime.notice)).font(.footnote)
        TextField(l(.name), text: $model.contact).textContentType(.name)
          .focused($field, equals: .name).submitLabel(.next).onSubmit { field = .city }
          .accessibilityLabel(l(.name)).accessibilityIdentifier("name")
        if !Runtime.demo {
          TextField(l(.email), text: $model.email)
            .keyboardType(.emailAddress).textInputAutocapitalization(.never)
            .autocorrectionDisabled().textContentType(.emailAddress)
            .accessibilityIdentifier("orderEmail")
          Text(l(.dueOnReceipt)).font(.footnote)
        }
        TextField(l(.city), text: $model.city).textContentType(.addressCity)
          .focused($field, equals: .city).submitLabel(store.requiresStreet ? .next : .done).onSubmit
        { field = store.requiresStreet ? .street : nil }
          .accessibilityLabel(l(.city)).accessibilityIdentifier("city")
        if store.requiresStreet {
          TextField(l(.street), text: $model.street).textContentType(.streetAddressLine1)
            .focused($field, equals: .street).submitLabel(.done).onSubmit { field = nil }
            .accessibilityIdentifier("street")
        }
        OrderPricing(l: l, theme: theme, editable: false)
        PrimaryAction(l(.review), theme: theme, action: review)
          .disabled(!store.valid || (!Runtime.demo && !store.validEmail)).accessibilityIdentifier("review")
      }.textFieldStyle(.roundedBorder).padding(20)
    }.background(theme.paper).scrollDismissesKeyboard(.interactively)
      .sheet(isPresented: $loginOpen) {
        NavigationStack {
          ShopLogin(l: l, theme: theme) {
            store.prepareCheckout(profile: center.current)
            loginOpen = false
          }.navigationTitle(l(.account))
            .toolbar {
              ToolbarItem(placement: .cancellationAction) {
                Button(l(.cancel)) { loginOpen = false }.disabled(center.busy)
              }
            }
        }.interactiveDismissDisabled(center.busy)
      }
  }
}

struct Summary: View {
  let theme: Theme
  let l: Language
  let confirmed: () -> Void
  let home: () -> Void
  @Environment(CustomerCenter.self) private var center
  @State private var problem = ""
  @Environment(StoreViewModel.self) private var store
  @Environment(\.openURL) private var openURL
  @State private var failed = false

  var body: some View {
    let message = store.message(
      note: l(
        Runtime.demo ? (store.quote.delivery == nil ? .shipping : .paymentNote) : Runtime.notice),
      language: l.rawValue)
    ScrollView {
      VStack(alignment: .leading, spacing: 22) {
        Text(l(.summary)).font(theme.heading).accessibilityAddTraits(.isHeader)
        Text(message).textSelection(.enabled).accessibilityIdentifier("receipt")
        if let remote = Runtime.backend {
          if store.submitting { ProgressView() }
          PrimaryAction(l(.submitOrder), theme: theme) {
            Task {
              guard !store.submitting else { return }
              problem = ""
              do {
                try await store.submit(using: center, remote: remote)
                confirmed()
              } catch ServiceProblem.conflict {
                problem = store.unresolved ? l(.uncertain) : l(.checkOrder)
                await store.refresh()
              } catch { problem = l(.uncertain) }
            }
          }.disabled(!store.valid || store.submitting).accessibilityIdentifier("submitOrder")
        } else if Runtime.demo {
          if let draft = store.draft(
            note: l(store.quote.delivery == nil ? .shipping : .paymentNote), language: l.rawValue)
          {
            PrimaryAction(l(.mail), theme: theme) { openURL(draft) { ok in failed = !ok } }
            if failed { Text(l(.failed)) }
          } else {
            Text(l(.demo)).accessibilityIdentifier("demo")
          }
          PrimaryAction(l(.placeDemo), theme: theme) {
            do {
              try store.completeDemo(using: center)
              confirmed()
            } catch { problem = l.problem(error) }
          }.disabled(!store.valid).accessibilityIdentifier("completeDemo")
        }
        if !problem.isEmpty { Text(problem).foregroundStyle(.red) }
        ShareLink(item: message) {
          Label(l(.share), systemImage: "square.and.arrow.up").frame(minHeight: 44)
        }
        Button(l(.home), action: home).frame(minHeight: 44).accessibilityIdentifier("home")
      }.frame(maxWidth: .infinity, alignment: .leading).padding(20)
    }.disabled(store.submitting).navigationBarBackButtonHidden(store.submitting)
      .background(theme.paper)
  }
}
