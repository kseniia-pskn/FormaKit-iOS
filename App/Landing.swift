import FormaDesign
import ShopCore
import StoreModel
import SwiftUI

extension ShopTab {
  var label: CopyKey {
    switch self {
    case .home: return .homeTab
    case .catalog: return .shopTab
    case .saved: return .saved
    case .bag: return .bag
    }
  }
  var icon: String {
    switch self {
    case .home: return "house"
    case .catalog: return "square.grid.2x2"
    case .saved: return "heart"
    case .bag: return "bag"
    }
  }
}

struct ShopBar: View {
  let l: Language
  let theme: Theme
  let tab: ShopTab
  let open: (ShopTab) -> Void
  @Environment(StoreViewModel.self) private var store
  var body: some View {
    let activeTab: ShopTab = store.config.catalog.shopTabs.contains(tab) ? tab : .catalog
    VStack(spacing: 0) {
      Divider()
      HStack(spacing: 0) {
        ForEach(store.config.catalog.shopTabs, id: \.self) { item in
          Button {
            open(item)
          } label: {
            VStack(spacing: 4) {
              Image(systemName: item.icon).symbolVariant(item == activeTab ? .fill : .none)
              Text(
                l(item.label)
                  + (item == .bag && store.cart.count > 0 ? " " + String(store.cart.count) : "")
              )
              .font(.caption2).multilineTextAlignment(.center)
            }.frame(maxWidth: .infinity, minHeight: 52)
          }.foregroundStyle(item == activeTab ? theme.accent : theme.ink.opacity(0.7))
            .accessibilityAddTraits(item == activeTab ? .isSelected : [])
            .accessibilityIdentifier("tab." + item.rawValue)
        }
      }
    }.background(theme.paper)
  }
}

struct CatalogSkeleton: View {
  let theme: Theme
  let l: Language
  var body: some View {
    VStack(alignment: .leading, spacing: 16) {
      theme.shape.fill(theme.ink.opacity(0.09)).frame(height: 180)
      HStack {
        ForEach(0..<3, id: \.self) { _ in
          theme.shape.fill(theme.ink.opacity(0.07)).frame(height: 130)
        }
      }
    }.accessibilityElement(children: .ignore).accessibilityLabel(l(.loading))
  }
}

struct Landing: View {
  let l: Language
  let theme: Theme
  let select: (Product) -> Void
  let browse: (String?, Bool) -> Void
  @Environment(StoreViewModel.self) private var store

  var body: some View {
    let doc = store.config.catalog
    let sections = doc.landingBlocks
    ScrollView {
      VStack(alignment: .leading, spacing: 22) {
        if store.loadFailed && !store.isLoading {
          Text(l(doc.products.isEmpty ? .loadFailed : .offlineCopy)).font(.footnote)
          Button(l(.retry)) { Task { await store.refresh() } }
        }
        if store.isLoading && doc.products.isEmpty {
          CatalogSkeleton(theme: theme, l: l)
        } else if !doc.products.isEmpty || !store.loadFailed {
          Text((doc.landingTitle ?? doc.heading).localized(l.rawValue))
            .font(theme.heading).accessibilityAddTraits(.isHeader)
          if !sections.contains(where: { $0.kind == .hero }) {
            explore
          }
          ForEach(sections) { block in
            content(block, doc)
          }
        }
      }.padding(20).frame(maxWidth: .infinity, alignment: .leading)
    }.background(theme.paper).refreshable { await store.refresh() }
  }

  private var explore: some View {
    PrimaryAction(l(.explore), theme: theme) { browse(nil, false) }
      .accessibilityIdentifier("browseAll")
  }

  @ViewBuilder private func content(_ block: HomeBlock, _ doc: CatalogDocument) -> some View {
    let source = doc.source(for: block)
    let title = (block.title ?? source?.title)?.localized(l.rawValue)
    let ids = block.productIDs ?? (block.kind == .hero ? [] : source?.productIDs ?? [])
    let products = ids.compactMap { store.product($0) }
    switch block.kind {
    case .hero:
      if let source, let id = source.productIDs.first, let first = store.product(id) {
        VStack(spacing: 10) {
          if products.isEmpty {
            banner(source, first, title)
          } else {
            ScrollView(.horizontal) {
              HStack(spacing: 0) {
                banner(source, first, title).containerRelativeFrame(.horizontal)
                ForEach(products) { item in
                  banner(nil, item, nil).containerRelativeFrame(.horizontal)
                }
              }.scrollTargetLayout()
            }.scrollTargetBehavior(.paging).scrollIndicators(.visible)
              .accessibilityIdentifier("heroCarousel")
          }
          explore
        }
      }
    case .shelf:
      if let title, !products.isEmpty { rail(title, products) }
    case .collections, .categories:
      let groups = store.config.collections.filter { !$0.productIDs.isEmpty }
      if !groups.isEmpty {
        Text(title ?? l(.collections)).font(.title3.bold())
        if block.kind == .categories {
          ScrollView(.horizontal) {
            HStack(spacing: 10) {
              ForEach(groups) { group in
                Button(group.title(language: l.rawValue)) { browse(group.id, false) }
                  .font(.subheadline.bold()).padding(.horizontal, 16).frame(minHeight: 44)
                  .background(theme.ink.opacity(0.07), in: Capsule())
                  .accessibilityIdentifier("category." + group.id)
              }
            }
          }.scrollIndicators(.hidden)
        } else {
          ForEach(groups) { group in
            Button {
              browse(group.id, false)
            } label: {
              HStack(spacing: 16) {
                let product = doc.products.first { group.productIDs.contains($0.id) }
                ProductImage(source: product?.cover, theme: theme).frame(width: 54)
                Text(group.title(language: l.rawValue)).font(.headline)
                Spacer()
                Image(systemName: "arrow.up.right")
              }.foregroundStyle(theme.ink)
            }.accessibilityIdentifier("collection." + group.id)
          }
        }
      }
    case .sale:
      if doc.products.contains(where: {
        $0.variants.contains { $0.isAvailable && $0.compareAt != nil }
      }) {
        Button {
          browse(nil, true)
        } label: {
          Label(title ?? l(.saleShelf), systemImage: "tag").frame(
            maxWidth: .infinity, minHeight: 48
          )
          .background(theme.ink.opacity(0.06), in: theme.buttonShape)
        }.accessibilityIdentifier("saleShelf")
      }
    case .recent:
      if !store.recentProducts.isEmpty { rail(title ?? l(.recent), store.recentProducts) }
    case .benefits, .reviews, .faq:
      if let title {
        InformationBlock(block: block, title: title, theme: theme, language: l.rawValue)
      }
    }
  }

  private func banner(_ section: HomeSection?, _ product: Product, _ title: String?) -> some View {
    VStack(alignment: .leading, spacing: 12) {
      HStack(spacing: 12) {
        VStack(alignment: .leading, spacing: 8) {
          Text(title ?? product.title.localized(l.rawValue)).font(
            .system(.title2, design: theme.typeface, weight: .semibold))
          if let subtitle = section?.subtitle {
            Text(subtitle.localized(l.rawValue)).font(.subheadline)
          }
          if section == nil {
            Text(product.available ? store.config.currency.format(product.cents) : l(.soldOut))
              .font(.headline)
            Button(l(.viewProduct)) { select(product) }.font(.subheadline.bold()).frame(
              minHeight: 44)
          }
          if let code = section?.code {
            Button {
              store.applyPromo(store.promo == code ? "" : code)
            } label: {
              Text((store.promo == code ? "✓ " + l(.remove) : l(.useCode)) + " " + code)
                .font(.caption.bold()).padding(9).background(theme.paper, in: theme.buttonShape)
            }.accessibilityIdentifier("promo." + code)
          }
        }
        Spacer(minLength: 0)
        Button {
          select(product)
        } label: {
          ProductImage(source: product.cover, theme: theme).frame(width: 116)
        }.accessibilityLabel(product.title.localized(l.rawValue)).accessibilityIdentifier(
          "hero." + product.id)
      }
    }.padding(15).background(theme.accent.opacity(0.09), in: theme.shape)
  }

  private func rail(_ title: String, _ products: [Product]) -> some View {
    VStack(alignment: .leading, spacing: 12) {
      Text(title).font(.title3.bold())
      ScrollView(.horizontal) {
        HStack(alignment: .top, spacing: 14) {
          ForEach(products) { product in
            Button {
              select(product)
            } label: {
              VStack(alignment: .leading, spacing: 6) {
                ProductImage(source: product.cover, theme: theme)
                Text(product.title.localized(l.rawValue)).font(theme.itemTitle)
                Text(product.available ? store.config.currency.format(product.cents) : l(.soldOut))
                  .font(.subheadline.monospacedDigit())
              }.frame(width: 128, alignment: .leading)
            }.buttonStyle(.plain).accessibilityIdentifier("pick." + product.id)
          }
        }
      }.scrollIndicators(.hidden)
    }
  }
}

private struct InformationBlock: View {
  let block: HomeBlock
  let title: String
  let theme: Theme
  let language: String

  var body: some View {
    let entries = block.items ?? []
    VStack(alignment: .leading, spacing: 14) {
      Text(title).font(.title3.bold()).accessibilityAddTraits(.isHeader)
      ForEach(entries.indices, id: \.self) { index in
        let item = entries[index]
        let name = item.title.localized(language)
        let text = item.body.localized(language)
        if block.kind == .faq {
          Divider()
          DisclosureGroup {
            Text(text).font(.subheadline).frame(maxWidth: .infinity, alignment: .leading).padding(
              .top, 8)
          } label: {
            Text(name).font(.headline).frame(minHeight: 36)
          }.accessibilityIdentifier("faq." + block.id + "." + String(index))
        } else {
          HStack(alignment: .top, spacing: 12) {
            Image(systemName: block.kind == .reviews ? "quote.opening" : "checkmark.circle")
              .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 5) {
              Text(name).font(.headline)
              Text(text).font(.subheadline)
            }
          }.frame(maxWidth: .infinity, alignment: .leading)
        }
      }
    }.padding(block.kind == .faq ? 0 : 16)
      .background(theme.ink.opacity(block.kind == .faq ? 0 : 0.05), in: theme.shape)
  }
}
