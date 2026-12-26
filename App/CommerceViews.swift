import FormaDesign
import ShopCore
import StoreModel
import SwiftUI

struct FilterSheet: View {
  let l: Language
  @Environment(StoreViewModel.self) private var store
  @Environment(\.dismiss) private var dismiss
  var body: some View {
    @Bindable var model = store
    NavigationStack {
      Form {
        Section {
          Toggle(l(.stockOnly), isOn: $model.filters.inStockOnly).accessibilityIdentifier(
            "stockOnly")
          Toggle(l(.saleOnly), isOn: $model.filters.saleOnly).accessibilityIdentifier("saleOnly")
        }
        ForEach(store.config.facets) { facet in
          Section(facet.attribute.name.localized(l.rawValue)) {
            ForEach(facet.options, id: \.self) { value in
              let isOn = store.filters.attributes[facet.id]?.contains(value.localized()) == true
              Button {
                store.filters.toggle(facet.id, value: value.localized())
              } label: {
                HStack {
                  Text(value.localized(l.rawValue)).foregroundStyle(.primary)
                  Spacer()
                  Image(systemName: isOn ? "checkmark.circle.fill" : "circle")
                }
              }.accessibilityAddTraits(isOn ? .isSelected : [])
            }
          }
        }
        Button(l(.clearFilters)) {
          store.filters.attributes.removeAll()
          store.filters.inStockOnly = false
          store.filters.saleOnly = false
          store.filters.maxCents = nil
        }
      }
      .navigationTitle(l(.filters))
      .toolbar {
        ToolbarItem(placement: .confirmationAction) {
          Button(l(.done) + " · " + String(store.items.count)) { dismiss() }
            .accessibilityIdentifier("filterDone")
        }
      }
    }
  }
}

struct OrderPricing: View {
  let l: Language
  let theme: Theme
  let editable: Bool
  @State private var input = ""
  @Environment(StoreViewModel.self) private var store
  var body: some View {
    let q = store.quote
    let currency = store.config.currency
    VStack(alignment: .leading, spacing: 14) {
      if editable, let commerce = store.config.catalog.commerce {
        if !commerce.coupons.isEmpty {
          HStack {
            TextField(l(.coupon), text: $input).autocorrectionDisabled()
              .textInputAutocapitalization(.characters).textFieldStyle(.roundedBorder)
              .onSubmit { store.applyPromo(input) }.accessibilityIdentifier("promoInput")
            Button(l(.apply)) { store.applyPromo(input) }.accessibilityIdentifier("applyCode")
          }
          if !q.code.isEmpty {
            HStack {
              switch q.couponState {
              case .none: EmptyView()
              case .unknown: Text(l(.unknownCode))
              case .minimum(let amount):
                Text(q.code + " · " + l(.minimum) + " " + currency.format(amount))
              case .applied: Text(q.code + " · " + l(.applied))
              }
              Spacer()
              Button(l(.remove)) {
                store.applyPromo("")
                input = ""
              }
            }.font(.footnote)
          }
        }
        if !commerce.delivery.isEmpty {
          Text(l(.delivery)).font(.headline)
          ForEach(commerce.delivery) { option in
            let chosen = q.delivery?.id == option.id
            let cost = store.quote(for: option.id).shipping
            Button {
              store.deliveryID = option.id
            } label: {
              HStack {
                Image(systemName: chosen ? "checkmark.circle.fill" : "circle")
                VStack(alignment: .leading, spacing: 4) {
                  Text(option.title.localized(l.rawValue)).font(.subheadline.bold())
                  Text(option.estimate.localized(l.rawValue)).font(.caption)
                  if let limit = option.freeFrom {
                    Text(l(.freeFrom) + " " + currency.format(limit)).font(.caption)
                  }
                }
                Spacer()
                Text(cost == 0 ? l(.free) : currency.format(cost)).font(.subheadline)
              }.foregroundStyle(theme.ink).padding(10)
                .background(theme.ink.opacity(chosen ? 0.09 : 0.035), in: theme.shape)
            }.accessibilityAddTraits(chosen ? .isSelected : [])
              .accessibilityIdentifier("ship." + option.id)
          }
        }
      }
      Divider()
      LabeledContent(l(.merchandise), value: currency.format(q.subtotal))
      if q.discount > 0 {
        LabeledContent(q.code, value: "−" + currency.format(q.discount))
      }
      if let option = q.delivery {
        LabeledContent(option.title.localized(l.rawValue), value: currency.format(q.shipping))
      }
      LabeledContent(l(.total), value: currency.format(q.total)).font(.headline)
        .accessibilityIdentifier("orderTotal")
      Text(l(Runtime.demo ? (q.delivery == nil ? .shipping : .paymentNote) : Runtime.notice)).font(
        .footnote)
    }.onAppear { input = store.promo }
  }
}
