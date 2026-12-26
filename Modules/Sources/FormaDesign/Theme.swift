import ShopCore

public enum ThemePreset: String, CaseIterable, Sendable {
  case brand = "Brand"
  case minimal = "Minimal"
  case soft = "Soft"
  case bold = "Bold"
  public var columns: Int { self == .bold ? 1 : 2 }
  public var radius: Double { self == .minimal ? 2 : self == .soft ? 26 : 8 }
}

#if canImport(SwiftUI)
  import SwiftUI

  /// Optional per-brand overrides for the existing three style presets.
  public struct ThemeTokens: Sendable {
    public let paper: UInt32?
    public let ink: UInt32?
    public let accent: UInt32?
    public let actionInk: UInt32?
    public let radius: Double?
    public init(
      paper: UInt32? = nil, ink: UInt32? = nil, accent: UInt32? = nil,
      actionInk: UInt32? = nil, radius: Double? = nil
    ) {
      self.paper = paper
      self.ink = ink
      self.accent = accent
      self.actionInk = actionInk
      self.radius = radius
    }
  }

  public struct Theme {
    public let preset: ThemePreset
    public let tokens: ThemeTokens
    public let design: StoreDesign?
    public init(
      _ preset: ThemePreset, tokens: ThemeTokens = ThemeTokens(), design: StoreDesign? = nil
    ) {
      self.design = preset == .brand ? design : nil
      self.preset = (preset == .brand && design == nil) ? .minimal : preset
      if preset == .brand, let design {
        let p = design.colors
        func rgb(_ value: String) -> UInt32? { UInt32(value.dropFirst(), radix: 16) }
        self.tokens = ThemeTokens(
          paper: rgb(p.paper), ink: rgb(p.ink), accent: rgb(p.accent),
          actionInk: rgb(p.actionInk), radius: Double(design.radius))
      } else {
        self.tokens = tokens
      }
    }
    private func color(_ hex: UInt32) -> Color {
      Color(
        red: Double((hex >> 16) & 255) / 255, green: Double((hex >> 8) & 255) / 255,
        blue: Double(hex & 255) / 255)
    }
    public var columns: Int { design?.cards == .editorial ? 1 : preset.columns }
    public var panel: Bool { design?.cards == .panel || preset == .soft }
    public var dark: Bool { design?.mode == .dark || preset == .bold }
    public var typeface: Font.Design {
      switch design?.face {
      case .serif: return .serif
      case .rounded: return .rounded
      case .mono: return .monospaced
      default: return .default
      }
    }
    public var itemTitle: Font {
      if let design {
        return .system(
          .headline, design: typeface, weight: design.face == .serif ? .regular : .semibold)
      }
      return preset == .minimal ? .system(.title3, design: .serif) : .headline
    }
    public var buttonShape: RoundedRectangle {
      guard let design else { return shape }
      return RoundedRectangle(cornerRadius: CGFloat(design.buttonRadius), style: .continuous)
    }
    public var paper: Color {
      color(tokens.paper ?? (preset == .minimal ? 0xFAF7EF : preset == .soft ? 0xF1EAFE : 0x151515))
    }
    public var ink: Color { color(tokens.ink ?? (preset == .bold ? 0xFFFFFF : 0x20211E)) }
    public var accent: Color {
      color(
        tokens.accent ?? (preset == .minimal ? 0x191A17 : preset == .soft ? 0x6031AA : 0xD2FF4A))
    }
    public var actionInk: Color {
      color(tokens.actionInk ?? (preset == .bold ? 0x151515 : 0xFFFFFF))
    }
    public var heading: Font {
      switch preset {
      case .brand:
        return .system(
          .largeTitle, design: typeface, weight: design?.face == .serif ? .regular : .bold)
      case .minimal: return .system(.largeTitle, design: .serif)
      case .soft: return .system(.largeTitle, design: .rounded, weight: .bold)
      case .bold: return .system(.largeTitle, weight: .black)
      }
    }
    public var shape: RoundedRectangle {
      RoundedRectangle(cornerRadius: CGFloat(tokens.radius ?? preset.radius), style: .continuous)
    }
  }

  public struct PrimaryAction: View {
    public let title: String
    public let theme: Theme
    public let action: () -> Void
    @Environment(\.isEnabled) private var enabled
    public init(_ title: String, theme: Theme, action: @escaping () -> Void) {
      self.title = title
      self.theme = theme
      self.action = action
    }
    public var body: some View {
      Button(action: action) {
        Text(title).font(.headline).multilineTextAlignment(.center)
          .padding().frame(maxWidth: .infinity, minHeight: 50)
          .foregroundStyle(theme.actionInk)
          .background(theme.accent, in: theme.buttonShape)
      }.buttonStyle(.plain).opacity(enabled ? 1 : 0.55)
    }
  }
#endif
