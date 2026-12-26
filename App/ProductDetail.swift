import FormaDesign
import ShopCore
import StoreModel
import SwiftUI

struct ProductDetail: View {
  let product: Product
  let theme: Theme
  let l: Language
  let showBag: () -> Void
  @Environment(StoreViewModel.self) private var store
  @State private var chosenID: String?
  @State private var imageChoice: String?

  private var selected: ProductVariant? {
    product.variants.first(where: { $0.id == chosenID })
      ?? store.displayOffer(for: product) ?? product.startingVariant
  }

  var body: some View {
    let variant = selected
    ScrollView {
      VStack(alignment: .leading, spacing: 18) {
        Gallery(
          images: product.gallery(for: variant), selection: $imageChoice, theme: theme,
          title: product.title.localized(l.rawValue), l: l
        )
        .overlay(alignment: .topTrailing) {
          FavoriteButton(product: product, theme: theme, l: l).padding(6)
        }
        Text(product.title.localized(l.rawValue)).font(theme.heading).accessibilityAddTraits(
          .isHeader)
        if let variant {
          PriceLabel(variant: variant, currency: store.config.currency, theme: theme, l: l)
          Text(variant.isAvailable ? l(.inStock) + " · " + String(variant.stock) : l(.soldOut))
            .font(.subheadline.weight(.medium)).accessibilityIdentifier("availability")
          Text(variant.sku).font(.caption.monospaced()).foregroundStyle(.secondary)
          Text(l(.variants)).font(.headline)
          VStack(spacing: 8) {
            ForEach(product.variants) { offer in
              Button {
                chosenID = offer.id
                if let image = offer.image { imageChoice = image }
              } label: {
                HStack(alignment: .top) {
                  VStack(alignment: .leading, spacing: 5) {
                    Text(offer.label(l.rawValue)).font(.subheadline.weight(.medium))
                    Text(
                      offer.isAvailable ? store.config.currency.format(offer.price) : l(.soldOut)
                    ).font(.caption)
                  }
                  Spacer()
                  if variant.id == offer.id { Image(systemName: "checkmark.circle.fill") }
                }
                .foregroundStyle(theme.ink)
                .padding(12).frame(minHeight: 44)
                .background(theme.ink.opacity(0.045), in: theme.shape)
                .overlay(
                  theme.shape.strokeBorder(
                    variant.id == offer.id ? theme.accent : theme.ink.opacity(0.14),
                    lineWidth: variant.id == offer.id ? 2 : 1))
              }.buttonStyle(.plain)
                .accessibilityAddTraits(variant.id == offer.id ? .isSelected : [])
                .accessibilityIdentifier("variant." + offer.id)
            }
          }
          let full =
            store.quantity(productID: product.id, variantID: variant.id) >= variant.orderLimit
          PrimaryAction(
            !variant.isAvailable
              ? l(.soldOut)
              : full ? l(.limit) : l(.add) + " · " + store.config.currency.format(variant.price),
            theme: theme
          ) {
            if store.add(productID: product.id, variantID: variant.id) { showBag() }
          }.disabled(full).accessibilityIdentifier("add")
          if !variant.attributes.isEmpty {
            AttributesSection(title: l(.selectedOptions), values: variant.attributes, l: l)
          }
        }
        if !product.description.localized(l.rawValue).isEmpty {
          Text(l(.description)).font(.headline)
          Text(product.description.localized(l.rawValue))
        }
        if !product.specifications.isEmpty {
          AttributesSection(title: l(.specs), values: product.specifications, l: l)
        }
        RelatedProducts(product: product, theme: theme, l: l).id(product.id)
      }.padding(20)
    }.background(theme.paper)
      .onAppear {
        if chosenID == nil, imageChoice == nil { imageChoice = selected?.image }
      }
  }
}

private struct Gallery: View {
  let images: [String]
  @Binding var selection: String?
  let theme: Theme
  let title: String
  let l: Language
  private var visible: String? {
    selection.flatMap { images.contains($0) ? $0 : nil } ?? images.first
  }
  var body: some View {
    VStack(alignment: .leading, spacing: 8) {
      if !images.isEmpty {
        pages
        if images.count > 1 { thumbnails }
      } else {
        ProductImage(source: nil, theme: theme)
      }
    }.frame(maxWidth: 440)
  }

  private var pageSelection: Binding<String> {
    Binding<String>(get: { visible ?? "" }, set: { selection = $0 })
  }

  private var pages: some View {
    TabView(selection: pageSelection) {
      ForEach(images, id: \.self) { image in
        ProductImage(source: image, theme: theme).tag(image)
      }
    }
    .tabViewStyle(.page(indexDisplayMode: .never))
    .aspectRatio(4.0 / 5.0, contentMode: .fit)
    .accessibilityLabel(title + " · " + l(.gallery))
  }

  private var thumbnails: some View {
    ScrollView(.horizontal) {
      HStack {
        ForEach(images.indices, id: \.self) { index in
          thumbnail(at: index)
        }
      }
    }
    .scrollIndicators(.hidden)
  }

  private func thumbnail(at index: Int) -> some View {
    let image: String = images[index]
    let active: Bool = visible == image
    let outline: Color = active ? theme.accent : .clear
    let traits: AccessibilityTraits = active ? .isSelected : []
    let caption: String = l(.gallery) + " " + String(index + 1)
    return Button(action: { selection = image }) {
      ProductImage(source: image, theme: theme)
        .frame(width: 56, height: 70)
        .overlay { theme.shape.strokeBorder(outline, lineWidth: 2) }
    }
    .buttonStyle(.plain)
    .accessibilityLabel(Text(caption))
    .accessibilityAddTraits(traits)
    .accessibilityIdentifier("gallery." + String(index))
  }
}

private struct AttributesSection: View {
  let title: String
  let values: [ProductAttribute]
  let l: Language
  var body: some View {
    VStack(alignment: .leading, spacing: 10) {
      Text(title).font(.headline)
      ForEach(values) { attribute in
        VStack(alignment: .leading, spacing: 3) {
          Text(attribute.name.localized(l.rawValue)).font(.caption).foregroundStyle(.secondary)
          Text(attribute.value.localized(l.rawValue))
        }
        Divider()
      }
    }
  }
}
