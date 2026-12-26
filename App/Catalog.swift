import FormaDesign
import ShopCore
import StoreModel
import SwiftUI

struct ProductImage: View {
  let source: String?
  let theme: Theme
  private var placeholder: some View {
    Rectangle().fill(theme.ink.opacity(0.08)).overlay(
      Image(systemName: "photo").foregroundStyle(theme.ink.opacity(0.4)))
  }
  var body: some View {
    ZStack {
      theme.ink.opacity(0.04)
      if let source {
        if let url = URL(string: source), url.scheme == "https" {
          RemoteImage(url: url)
        } else {
          Image(source).resizable().scaledToFit()
        }
      } else {
        placeholder
      }
    }
    .aspectRatio(4.0 / 5.0, contentMode: .fit)
    .clipShape(theme.shape).accessibilityHidden(true)
  }
}

struct PriceLabel: View {
  let variant: ProductVariant
  let currency: Currency
  let theme: Theme
  let l: Language
  var body: some View {
    VStack(alignment: .leading, spacing: 3) {
      Text(currency.format(variant.price)).font(.headline.monospacedDigit())
        .foregroundStyle(theme.accent)
        .accessibilityIdentifier("currentPrice")
      if let old = variant.compareAt {
        HStack(spacing: 6) {
          Text(currency.format(old)).strikethrough()
            .accessibilityLabel(l(.oldPrice) + " " + currency.format(old))
          if let percent = variant.savingsPercent { Text("−\(percent)%").bold() }
        }.font(.caption).foregroundStyle(.secondary)
      }
    }
  }
}

struct Catalog: View {
  let theme: Theme
  let l: Language
  let select: (Product) -> Void
  @Environment(StoreViewModel.self) private var store
  @Environment(\.dynamicTypeSize) private var typeSize

  var body: some View {
    @Bindable var model = store
    let matches = store.items
    ScrollView {
      VStack(alignment: .leading, spacing: 18) {
        Text(
          store.filters.favoritesOnly
            ? l(.saved) : store.config.catalog.heading.localized(l.rawValue)
        )
        .font(theme.heading).accessibilityAddTraits(.isHeader)
        .textCase(theme.preset == .bold ? .uppercase : nil)
        if store.loadFailed {
          Text(l(store.config.products.isEmpty ? .loadFailed : .offlineCopy)).font(.footnote)
          Button(l(.retry)) { Task { await store.refresh() } }.disabled(store.isLoading)
        }
        if store.isLoading && store.config.products.isEmpty { CatalogSkeleton(theme: theme, l: l) }
        HStack {
          Image(systemName: "magnifyingglass").accessibilityHidden(true)
          TextField(l(.search), text: $model.query).autocorrectionDisabled()
            .accessibilityIdentifier("search")
          if !store.query.isEmpty {
            Button {
              store.query = ""
            } label: {
              Image(systemName: "xmark.circle.fill").frame(width: 44, height: 44)
            }.accessibilityLabel(l(.clear))
          }
        }.padding(.horizontal, 12).frame(minHeight: 48)
          .background(theme.ink.opacity(0.065), in: theme.shape)
        DiscoveryBar(theme: theme, l: l)
        if matches.isEmpty && !store.isLoading {
          Text(l(store.filters.favoritesOnly && store.favorites.isEmpty ? .noSaved : .emptySearch))
            .accessibilityIdentifier("noResults")
        }
        if store.filters != CatalogFilter() || !store.query.isEmpty {
          Button(l(.reset)) { store.resetCatalog() }.font(.subheadline).frame(minHeight: 44)
            .accessibilityIdentifier("reset")
        }
        LazyVGrid(
          columns: Array(
            repeating: GridItem(.flexible(), spacing: 15),
            count: typeSize.isAccessibilitySize ? 1 : theme.columns), spacing: 24
        ) {
          ForEach(matches) { product in
            ZStack(alignment: .topTrailing) {
              Button {
                select(product)
              } label: {
                ProductTile(
                  product: product, offer: store.displayOffer(for: product),
                  currency: store.config.currency, theme: theme, l: l)
              }.buttonStyle(.plain)
                .accessibilityElement(children: .combine)
                .accessibilityIdentifier("product.\(product.id)")
              FavoriteButton(product: product, theme: theme, l: l).padding(4)
            }
          }
        }
      }.padding(20)
    }.background(theme.paper).scrollDismissesKeyboard(.interactively)
      .refreshable { await store.refresh() }
  }
}

struct ProductTile: View {
  let product: Product
  let offer: ProductVariant?
  let currency: Currency
  let theme: Theme
  let l: Language
  var body: some View {
    VStack(alignment: .leading, spacing: 8) {
      ProductImage(source: offer?.image ?? product.cover, theme: theme)
        .overlay(alignment: .bottomLeading) {
          if offer?.isAvailable == false {
            Text(l(.soldOut)).font(.caption.weight(.semibold)).padding(6)
              .background(theme.paper).padding(5)
          }
        }
      Text(product.title.localized(l.rawValue))
        .font(theme.itemTitle)
        .textCase(theme.preset == .bold ? .uppercase : nil)
      if let offer {
        if product.startingVariant?.id != offer.id {
          Text(offer.label(l.rawValue)).font(.caption)
        } else if product.variants.contains(where: { $0.price != offer.price }) {
          Text(l(.fromPrice)).font(.caption)
        }
        PriceLabel(variant: offer, currency: currency, theme: theme, l: l)
      }
    }.frame(maxWidth: .infinity, alignment: .leading)
      .padding(theme.panel ? 10 : 0)
      .background(theme.panel ? theme.ink.opacity(0.065) : Color.clear, in: theme.shape)
  }
}
