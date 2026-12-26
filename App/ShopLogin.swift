import FormaDesign
import ShopCore
import StoreModel
import SwiftUI

struct ShopLogin: View {
  let l: Language
  let theme: Theme
  let finished: () -> Void
  @Environment(CustomerCenter.self) private var center
  @Environment(StoreViewModel.self) private var store
  @State private var email = ""
  @State private var password = ""
  @State private var failed = false
  @State private var pending = false
  @State private var loginTask: Task<Void, Never>?

  var body: some View {
    if Runtime.environment != .production {
      LocalLogin(l: l, theme: theme, finished: finished)
    } else if let backend = Runtime.backend, Runtime.accounts {
      Form {
        TextField(l(.email), text: $email).textInputAutocapitalization(.never)
          .autocorrectionDisabled().keyboardType(.emailAddress).textContentType(.username)
        SecureField(l(.password), text: $password).textContentType(.password)
        if store.cart.count > 0 || !store.favorites.isEmpty { Text(l(.moveBag)) }
        if failed { Text(l(.authFailed)).foregroundStyle(.red) }
        if pending { ProgressView() }
        Button(l(.login)) {
          pending = true
          failed = false
          loginTask = Task {
            defer {
              pending = false
              password = ""
            }
            do {
              let user = try await backend.login(
                email: email.trimmingCharacters(in: .whitespacesAndNewlines), password: password)
              try Task.checkCancellation()
              try center.adoptVerifiedIdentity(id: user.id, name: user.name)
              Runtime.identity.session = user
              CustomerServices.sync(store, with: center)
              finished()
            } catch { failed = true }
          }
        }.disabled(email.isEmpty || password.isEmpty)
      }.disabled(pending).onDisappear {
        loginTask?.cancel()
        password = ""
      }
    }
  }
}

struct SyncControls: View {
  let l: Language
  @Environment(SyncDriver.self) private var sync
  @Environment(CustomerCenter.self) private var center
  @Environment(StoreViewModel.self) private var store

  private func run(_ choice: ConflictChoice? = nil) {
    Task { await sync.sync(store: store, center: center, resolve: choice) }
  }
  var body: some View {
    Section {
      switch sync.phase {
      case .idle: EmptyView()
      case .busy: ProgressView()
      case .saved: Label(l(.syncOK), systemImage: "checkmark.icloud")
      case .offline, .failed: Text(l(.syncPending))
      case .conflict:
        Text(l(.syncConflict))
        Button(l(.keepLocal)) { run(.local) }
        Button(l(.keepServer)) { run(.server) }
      }
      Button(l(.syncNow)) { run() }.disabled(sync.phase == .busy)
    }
  }
}
