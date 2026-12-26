import Foundation
import Observation
import ShopCore

public enum SyncPhase: Equatable, Sendable { case idle, busy, saved, offline, conflict, failed }
public enum ConflictChoice { case local, server }

/// Synchronizes complete, revisioned snapshots. A stale writer cannot silently replace another device's state.
@MainActor @Observable public final class SyncDriver {
  public private(set) var phase: SyncPhase = .idle
  public let remote: (any AccountRemote)?
  private var last: VersionedAccount?
  private var pendingConflict: VersionedAccount?
  private var running = false
  private var rerun = false
  private var owner: String?
  public init(remote: (any AccountRemote)?) { self.remote = remote }

  public func sync(store: StoreViewModel, center: CustomerCenter, resolve: ConflictChoice? = nil)
    async
  {
    guard !center.busy, let remote else { return }
    if running {
      rerun = true
      return
    }
    guard let state = store.snapshot(using: center) else {
      last = nil
      pendingConflict = nil
      owner = nil
      phase = .idle
      return
    }
    if owner != state.customer.id {
      last = nil
      pendingConflict = nil
      owner = state.customer.id
    }
    if pendingConflict != nil && resolve == nil {
      phase = .conflict
      return
    }
    running = true
    phase = .busy
    do {
      let version = try await remote.read(user: state.customer.id)
      if let version {
        try version.state.validate(store: state.storeID, user: state.customer.id)
        guard version.revision > 0 else { throw ServiceProblem.badResponse }
      }
      if store.snapshot(using: center) != state {
        rerun = true
      } else if let version, version.state == state {
        last = version
        phase = .saved
        pendingConflict = nil
      } else if let version, resolve == .server, let pendingConflict,
        pendingConflict.revision != version.revision
      {
        self.pendingConflict = version
        phase = .conflict
      } else if let version,
        resolve == .server
          || (resolve == nil
            && (last?.state == state
              || (last == nil && store.canRestoreCloudProfile(using: center))))
      {
        try store.restoreSnapshot(version.state, using: center)
        last = version
        pendingConflict = nil
        phase = .saved
      } else if let version,
        version.revision != last?.revision
          && !(resolve == .local && pendingConflict?.revision == version.revision)
      {
        pendingConflict = version
        phase = .conflict
      } else if version == nil && (last != nil || pendingConflict != nil) {
        phase = .conflict
      } else {
        let revision = try await remote.put(state, expected: version?.revision ?? 0)
        last = VersionedAccount(revision: revision, state: state)
        pendingConflict = nil
        phase = .saved
        if store.snapshot(using: center) != state { rerun = true }
      }
    } catch ServiceProblem.conflict {
      pendingConflict = nil
      phase = .conflict
    } catch ServiceProblem.offline { phase = .offline } catch { phase = .failed }
    running = false
    if rerun {
      rerun = false
      await sync(store: store, center: center)
    }
  }
}
