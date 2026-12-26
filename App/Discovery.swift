import FormaDesign
import ShopCore
import StoreModel
import SwiftUI

struct FavoriteButton: View {
  let product: Product
  let theme: Theme
  let l: Language
  @Environment(StoreViewModel.self) private var store

  var body: some View {
    let saved = store.favorites.contains(product.id)
    Button {
      store.toggleFavorite(product.id)
    } label: {
      Image(systemName: saved ? "heart.fill" : "heart")
        .font(.body.weight(.medium))
        .foregroundStyle(theme.ink)
        .frame(width: 36, height: 36)
        .background(theme.paper, in: Circle())
        .frame(minWidth: 44, minHeight: 44)
        .contentShape(Rectangle())
    }
    .buttonStyle(.plain)
    .accessibilityLabel(l(saved ? .unsave : .save) + ", " + product.title.localized(l.rawValue))
    .accessibilityIdentifier("favorite.\(product.id)")
  }
}

struct DiscoveryBar: View {
  @State private var filtersOpen = false
  let theme: Theme
  let l: Language
  @Environment(StoreViewModel.self) private var store

  var body: some View {
    @Bindable var model = store
    VStack(alignment: .leading, spacing: 6) {
      ScrollView(.horizontal) {
        HStack(spacing: 8) {
          chip(l(.all), selected: store.filters.collectionID == nil) {
            store.filters.collectionID = nil
          }.accessibilityIdentifier("category.all")
          ForEach(store.config.collections) { group in
            chip(
              group.title(language: l.rawValue), selected: group.id == store.filters.collectionID
            ) {
              store.filters.collectionID = group.id
            }.accessibilityIdentifier("category.\(group.id)")
          }
        }
      }.scrollIndicators(.hidden)
      HStack {
        Button {
          store.filters.favoritesOnly.toggle()
        } label: {
          Label(
            String(store.favorites.count),
            systemImage: store.filters.favoritesOnly ? "heart.fill" : "heart"
          )
          .frame(minWidth: 44, minHeight: 44)
        }
        .accessibilityLabel(l(.saved))
        .accessibilityValue(String(store.favorites.count))
        .accessibilityAddTraits(store.filters.favoritesOnly ? .isSelected : [])
        .accessibilityIdentifier("saved")
        Spacer()
        Button {
          filtersOpen = true
        } label: {
          HStack {
            Image(systemName: "slider.horizontal.3")
            if store.filters.activeCount > 0 { Text(String(store.filters.activeCount)) }
          }.frame(minWidth: 44, minHeight: 44)
        }.accessibilityLabel(l(.filters)).accessibilityIdentifier("filters")
          .sheet(isPresented: $filtersOpen) { FilterSheet(l: l) }
        if !store.config.priceLimits.isEmpty {
          Menu {
            Picker(l(.basePrice), selection: $model.filters.maxCents) {
              Text(l(.anyPrice)).tag(nil as Int?)
              ForEach(store.config.priceLimits, id: \.self) { price in
                Text("≤ " + store.config.currency.format(price)).tag(Optional(price))
              }
            }
          } label: {
            Text(
              store.filters.maxCents.map { "≤ " + store.config.currency.format($0) } ?? l(.price)
            )
            .frame(minHeight: 44)
          }.accessibilityLabel(l(.basePrice))
            .accessibilityValue(
              store.filters.maxCents.map { store.config.currency.format($0) } ?? l(.anyPrice)
            )
            .accessibilityIdentifier("price")
        }
        Menu {
          Picker(l(.sort), selection: $model.filters.sort) {
            Text(l(.featured)).tag(CatalogSort.featured)
            Text(l(.cheapest)).tag(CatalogSort.cheapest)
            Text(l(.priciest)).tag(CatalogSort.priciest)
            Text(l(.biggestDiscount)).tag(CatalogSort.biggestDiscount)
            Text(l(.alphabetical)).tag(CatalogSort.alphabetical)
          }
        } label: {
          Image(systemName: sortIcon)
            .frame(width: 44, height: 44)
        }.accessibilityLabel(l(.sort)).accessibilityIdentifier("sort")
      }.font(.subheadline.weight(.medium))
    }
  }

  private var sortIcon: String {
    switch store.filters.sort {
    case .featured: return "arrow.up.arrow.down"
    case .cheapest: return "arrow.up"
    case .priciest: return "arrow.down"
    case .biggestDiscount: return "percent"
    case .alphabetical: return "textformat.abc"
    }
  }

  private func chip(_ title: String, selected: Bool, action: @escaping () -> Void) -> some View {
    Button(action: action) {
      Text(title).font(.subheadline.weight(.medium))
        .padding(.horizontal, 14).padding(.vertical, 9)
        .foregroundStyle(selected ? theme.paper : theme.ink)
        .background(selected ? theme.ink : theme.ink.opacity(0.065), in: Capsule())
        .frame(minHeight: 44)
    }.buttonStyle(.plain).accessibilityAddTraits(selected ? .isSelected : [])
  }
}

struct RelatedProducts: View {
  let product: Product
  let theme: Theme
  let l: Language
  @Environment(StoreViewModel.self) private var store
  @ScaledMetric(relativeTo: .body) private var width: CGFloat = 124

  var body: some View {
    let related = store.related(to: product)
    if !related.isEmpty {
      Divider()
      Text(l(.related)).font(.headline).accessibilityAddTraits(.isHeader)
      ScrollView(.horizontal) {
        HStack(alignment: .top, spacing: 16) {
          ForEach(related) { product in
            NavigationLink(value: Page.item(product.id)) {
              VStack(alignment: .leading, spacing: 6) {
                ProductImage(source: product.cover, theme: theme)
                Text(product.title.localized(l.rawValue)).font(.headline)
                Text(store.config.currency.format(product.cents)).font(
                  .subheadline.monospacedDigit())
              }.frame(width: min(width, 230))
            }.buttonStyle(.plain)
              .accessibilityIdentifier("related.\(product.id)")
          }
        }
      }.scrollIndicators(.hidden)
    }
  }
}
