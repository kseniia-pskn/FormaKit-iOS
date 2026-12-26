import FormaDesign
import Foundation
import ShopCore
import StoreModel
import SwiftUI

@MainActor enum CustomerServices {
  static let testing = ProcessInfo.processInfo.arguments.contains("-uiTesting")
  static let root = testing ? "test." + UUID().uuidString : Runtime.namespace + Brand.active.cartKey
  static func center() -> CustomerCenter {
    let repository: any CustomerRepository
    if testing {
      repository = MemoryCustomers()
    } else {
      repository = FileCustomers(
        directory: URL.applicationSupportDirectory.appendingPathComponent(
          Runtime.namespace + "FormaDemoProfiles"))
    }
    let identity: any IdentityProvider
    if Runtime.environment == .production {
      identity = Runtime.identity
    } else {
      identity = DemoIdentityProvider()
    }
    return CustomerCenter(
      storeID: Brand.active.storeID, provider: identity, repository: repository)
  }
  static func sync(_ store: StoreViewModel, with center: CustomerCenter) {
    let id = center.current?.id
    let key = id.map { root + ".customer." + Data($0.utf8).base64EncodedString() } ?? root
    store.changeCustomer(
      to: id, storage: DefaultsStorage(key: key),
      favorites: DefaultsStorage(key: key + ".favorites"))
  }
}

extension Language {
  func problem(_ error: Error) -> String {
    switch error as? CustomerError {
    case .invalid: return self(.invalid)
    case .exists: return self(.exists)
    case .missing: return self(.missing)
    default: return self(.storageError)
    }
  }
  func status(_ order: Purchase) -> String {
    switch order.status {
    case .received: return self(.received)
    case .preparing: return self(.preparing)
    case .dispatched: return self(.dispatched)
    case .delivered: return self(order.pickup ? .collected : .delivered)
    }
  }
}

struct AccountPanel: View {
  let l: Language
  let theme: Theme
  let openBag: () -> Void
  @Environment(CustomerCenter.self) private var center
  @Environment(\.dismiss) private var dismiss
  var body: some View {
    NavigationStack {
      Group {
        if let profile = center.current {
          ProfileView(profile: profile, l: l, theme: theme, openBag: openBag)
        } else {
          ShopLogin(l: l, theme: theme, finished: {})
        }
      }
      .navigationTitle(l(.account))
      .toolbar {
        ToolbarItem(placement: .confirmationAction) {
          Button(l(.done)) { dismiss() }.disabled(center.busy).accessibilityIdentifier(
            "accountDone")
        }
      }
    }.interactiveDismissDisabled(center.busy)
  }
}

struct LocalLogin: View {
  let l: Language
  let theme: Theme
  let finished: () -> Void
  @Environment(CustomerCenter.self) private var center
  @Environment(StoreViewModel.self) private var store
  @State private var registering = true
  @State private var alias = ""
  @State private var name = ""
  @State private var problem = ""
  var body: some View {
    ScrollView {
      VStack(alignment: .leading, spacing: 16) {
        Text(l(Runtime.demo ? .demoAccount : .devNote)).font(.callout)
        TextField(l(.handle), text: $alias).textInputAutocapitalization(.never)
          .autocorrectionDisabled().accessibilityIdentifier("alias")
        Text(l(.handleHint)).font(.caption).foregroundStyle(.secondary)
        if registering {
          TextField(l(.name), text: $name).accessibilityIdentifier("profileName")
        }
        if store.cart.count > 0 || !store.favorites.isEmpty {
          Text(l(.moveBag)).font(.footnote)
        }
        if !problem.isEmpty { Text(problem).foregroundStyle(.red) }
        if center.busy { ProgressView() }
        PrimaryAction(l(registering ? .register : .login), theme: theme) {
          Task {
            do {
              try await center.enter(
                alias: alias, name: name, mode: registering ? .register : .signIn)
              CustomerServices.sync(store, with: center)
              finished()
            } catch { problem = l.problem(error) }
          }
        }.accessibilityIdentifier("submitProfile")
        Button(l(registering ? .login : .register)) {
          problem = ""
          registering.toggle()
        }.accessibilityIdentifier("authMode")
      }.textFieldStyle(.roundedBorder).padding(20).disabled(center.busy)
    }.background(theme.paper)
  }
}

private struct ProfileView: View {
  let profile: Customer
  let l: Language
  let theme: Theme
  let openBag: () -> Void
  @Environment(CustomerCenter.self) private var center
  @Environment(StoreViewModel.self) private var store
  @State private var name = ""
  @State private var note = ""
  @State private var editor: Address?
  @State private var removing: Address?
  @State private var deleting = false
  @Environment(SyncDriver.self) private var syncDriver

  private func perform(_ action: () throws -> Void) {
    do {
      try action()
      note = l(.savedChanges)
    } catch { note = l.problem(error) }
  }
  private func preference(_ key: WritableKeyPath<NotificationSettings, Bool>) -> Binding<Bool> {
    Binding(
      get: { profile.settings[keyPath: key] },
      set: { on in
        var next = profile.settings
        next[keyPath: key] = on
        perform { try center.setPreferences(next) }
      })
  }

  var body: some View {
    Form {
      if !Runtime.demo { SyncControls(l: l) }
      Section(l(.profile)) {
        TextField(l(.name), text: $name).accessibilityIdentifier("editName")
        Button(l(.applyChanges)) { perform { try center.rename(name) } }
          .disabled(name == profile.name)
        if !note.isEmpty { Text(note).font(.footnote) }
      }
      Section(l(.orders)) {
        if let service = Runtime.backend {
          Button(l(.refreshOrders)) {
            Task {
              do { try await center.refreshHistory(using: service); note = "" }
              catch { note = l(.syncPending) }
            }
          }
        }
        if profile.orders.isEmpty { Text(l(.noOrders)).foregroundStyle(.secondary) }
        ForEach(profile.orders) { order in
          NavigationLink {
            OrderRecord(id: order.id, l: l, theme: theme, openBag: openBag)
          } label: {
            HStack(spacing: 12) {
              ProductImage(source: order.lines.first?.thumbnail, theme: theme).frame(width: 46)
              VStack(alignment: .leading, spacing: 5) {
                HStack {
                  Text("#" + order.number).monospacedDigit()
                  Spacer()
                  Text(order.currency.format(order.total)).bold()
                }
                Text(order.date, style: .date).font(.caption)
                Text(l.status(order)).font(.subheadline).foregroundStyle(.secondary)
              }
            }
          }.accessibilityIdentifier("history." + order.number)
        }
      }
      Section(l(.addresses)) {
        ForEach(profile.addresses) { address in
          VStack(alignment: .leading, spacing: 6) {
            Text(address.label + (profile.primary?.id == address.id ? " · " + l(.primary) : ""))
              .bold()
            Text(address.city + ", " + address.street).font(.callout)
            Menu {
              Button(l(.editAddress)) { editor = address }
              if profile.primary?.id != address.id {
                Button(l(.makePrimary)) {
                  perform { try center.saveAddress(address, primary: true) }
                }
              }
              Button(l(.deleteAddress), role: .destructive) { removing = address }
            } label: {
              Label(l(.editAddress), systemImage: "ellipsis.circle")
            }
          }
        }
        Button(l(.newAddress)) { editor = Address() }.accessibilityIdentifier("newAddress")
      }
      Section {
        Toggle(l(.orderUpdates), isOn: preference(\.orderUpdates)).accessibilityIdentifier(
          "updates")
        Toggle(l(.offers), isOn: preference(\.offers))
      } header: {
        Text(l(.notifications))
      } footer: {
        if Runtime.demo { Text(l(.localPreferences)) }
      }
      Section {
        Button(l(.logout), role: .destructive) {
          Task {
            do {
              try await center.signOut()
              CustomerServices.sync(store, with: center)
            } catch { note = l.problem(error) }
          }
        }.accessibilityIdentifier("logout")
        Button(l(.deleteAccount), role: .destructive) { deleting = true }
          .disabled(store.submitting || syncDriver.phase == .busy)
          .confirmationDialog(l(.deleteAccount), isPresented: $deleting) {
            Button(l(.deleteAccount), role: .destructive) {
              Task {
                store.checkPending()
                guard !store.unresolved, !store.submitting, syncDriver.phase != .busy else {
                  note = l(.uncertain)
                  return
                }
                do {
                  let key = CustomerServices.root + ".customer." + Data(profile.id.utf8).base64EncodedString()
                  try await center.deleteAccount(using: Runtime.backend)
                  UserDefaults.standard.removeObject(forKey: key)
                  UserDefaults.standard.removeObject(forKey: key + ".favorites")
                  CustomerServices.sync(store, with: center)
                } catch { note = l.problem(error) }
              }
            }
            Button(l(.cancel), role: .cancel) {}
          } message: { Text(l(.deleteWarning)) }
      }
    }.disabled(center.busy)
      .onAppear { name = profile.name }
      .sheet(item: $editor) { address in AddressEditor(l: l, address: address) }
      .confirmationDialog(
        l(.deleteAddress),
        isPresented: Binding(
          get: { removing != nil }, set: { if !$0 { removing = nil } }
        ), presenting: removing
      ) { address in
        Button(l(.deleteAddress), role: .destructive) {
          perform { try center.removeAddress(address.id) }
        }
        Button(l(.cancel), role: .cancel) {}
      }
  }
}

private struct AddressEditor: View {
  let l: Language
  @State var address: Address
  @State private var primary = false
  @State private var problem = ""
  @Environment(CustomerCenter.self) private var center
  @Environment(\.dismiss) private var dismiss
  var body: some View {
    NavigationStack {
      Form {
        if Runtime.environment != .production { Text(l(.detailsHint)).font(.footnote) }
        TextField(l(.addressName), text: $address.label).accessibilityIdentifier("addressLabel")
        TextField(l(.city), text: $address.city).accessibilityIdentifier("addressCity")
        TextField(l(.street), text: $address.street).accessibilityIdentifier("addressStreet")
        if center.current?.primary != nil && center.current?.primary?.id != address.id {
          Toggle(l(.makePrimary), isOn: $primary)
        }
        if !problem.isEmpty { Text(problem).foregroundStyle(.red) }
        Button(l(.applyChanges)) {
          do {
            try center.saveAddress(address, primary: primary)
            dismiss()
          } catch { problem = l.problem(error) }
        }.disabled(!address.valid).accessibilityIdentifier("saveAddress")
      }.navigationTitle(l(.addresses))
        .toolbar {
          ToolbarItem(placement: .cancellationAction) { Button(l(.cancel)) { dismiss() } }
        }
    }
  }
}

struct PurchaseDetails: View {
  let order: Purchase
  let l: Language
  let theme: Theme
  var body: some View {
    VStack(alignment: .leading, spacing: 12) {
      Text("#" + order.number).font(.headline)
      Text(order.date, style: .date)
      HStack(spacing: 5) {
        let index = order.statusSteps.firstIndex(of: order.status) ?? 0
        ForEach(order.statusSteps.indices, id: \.self) { step in
          Capsule().fill(step <= index ? theme.accent : Color.secondary.opacity(0.2)).frame(
            height: 5)
        }
      }.accessibilityHidden(true)
      Text(l.status(order)).bold().accessibilityIdentifier("orderStatus")
      ForEach(order.lines) { line in
        HStack(spacing: 12) {
          ProductImage(source: line.thumbnail, theme: theme).frame(width: 56)
          VStack(alignment: .leading, spacing: 4) {
            Text(line.title.localized(l.rawValue)).bold()
            Text(
              line.variant.localized(l.rawValue) + " × " + String(line.count) + " · "
                + order.currency.format(line.price * line.count))
          }
        }
      }
      if let code = order.code {
        LabeledContent(code, value: "−" + order.currency.format(order.discount))
      }
      if let delivery = order.delivery {
        LabeledContent(delivery.localized(l.rawValue), value: order.currency.format(order.shipping))
      }
      Divider()
      LabeledContent(l(.total), value: order.currency.format(order.total)).bold()
      if Runtime.demo { Text(l(.demoOnly)).font(.footnote) }
    }
  }
}

private struct OrderRecord: View {
  let id: UUID
  let l: Language
  let theme: Theme
  let openBag: () -> Void
  @Environment(CustomerCenter.self) private var center
  @Environment(StoreViewModel.self) private var store
  @State private var problem = ""
  var body: some View {
    if let order = center.current?.orders.first(where: { $0.id == id }) {
      ScrollView {
        VStack(alignment: .leading, spacing: 20) {
          PurchaseDetails(order: order, l: l, theme: theme)
          if Runtime.demo, order.nextStatus != nil {
            Button(l(.advance)) {
              do { try center.advance(id) } catch { problem = l.problem(error) }
            }.accessibilityIdentifier("advance")
          }
          Button(l(.repeatOrder)) {
            store.reorder(order)
            openBag()
          }.buttonStyle(.borderedProminent).accessibilityIdentifier("repeatOrder")
          if !problem.isEmpty { Text(problem) }
        }.padding()
      }.navigationTitle(l(.orders))
    }
  }
}
