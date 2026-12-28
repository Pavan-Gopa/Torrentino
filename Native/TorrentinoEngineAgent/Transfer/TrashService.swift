// Layer: EngineAgent (Transfer) — WP-10 safe file operations.
// Role: per-item Trash operation. Performs the TOCTOU-safe, chain-validated
// move of ONE manifest entry to the platform Trash through an injected
// provider (so tests can simulate trash failures and partial results).
// Must-not: touch the journal, decide policy (shared skip happens before this
// type is consulted for ordinary entries), or permanently delete anything.
// Invariants: every failure is a typed TrashItemFailure; the item is only
// offered to the provider after FileSafetyValidator re-verified the chain;
// success is reported only when the provider reports success.

import Foundation

/// Typed per-item trash failure (WP-10 partial-trash evidence).
struct TrashItemFailure: Sendable, Equatable {
    let code: String
    let message: String
}

enum TrashOutcome: Sendable, Equatable {
    case trashed(relativePath: String, sizeBytes: Int64)
    case failed(TrashItemFailure)
}

/// The platform trash primitive. Injected so tests can fail or record calls
/// without touching the real Trash.
protocol TrashProviding: Sendable {
    /// Moves the item at `absolutePath` to the platform Trash.
    func moveToTrash(at absolutePath: String) throws
}

/// FileManager-based provider: Finder-visible Trash, cross-volume capable,
/// no permanent delete. Errors surface as NSError (typed below).
struct FileManagerTrashProvider: TrashProviding {
    func moveToTrash(at absolutePath: String) throws {
        let url = URL(fileURLWithPath: absolutePath)
        var resultingURL: NSURL?
        try FileManager.default.trashItem(at: url, resultingItemURL: &resultingURL)
    }
}

/// Per-item trash executor. Owns no state; the coordinator sequences journal
/// rows around each call.
struct TrashService {
    let trash: any TrashProviding

    init(trash: any TrashProviding = FileManagerTrashProvider()) {
        self.trash = trash
    }

    /// Trashes one manifest entry. Shared entries are never offered to the
    /// provider; verification failures and provider failures are typed.
    /// WP-10 Gate 7: the FULL chain is re-verified (verifyChain) immediately
    /// before the provider call, and the leaf identity is checked on an
    /// O_NOFOLLOW descriptor — a root/ancestor symlink swap or a same-size
    /// replacement since prepare refuses the mutation. Gate 1: a directory is
    /// trashed only after its manifest children were handled AND it is proven
    /// empty (verifyDirectoryEmpty) — unmanifested files inside it survive.
    func trash(
        entry: RemovalManifestItem,
        manifest: RemovalManifest
    ) -> TrashOutcome {
        let absolute = manifest.absolutePath(for: entry)
        // Chain first (Gate 7): every component from the save location down
        // to the leaf must be a real directory/file right now. Anchoring on
        // saveLocationPath distinguishes an unmounted/missing volume
        // (.unavailableRoot) from a multi-file torrent directory that was
        // never materialized or was already removed (.missing).
        if let issue = FileSafetyValidator.verifyChain(
            root: manifest.saveLocationPath,
            absolutePath: absolute
        ) {
            if case .missing = issue, entry.kind == .directory || entry.fileIdentity == nil {
                return .trashed(relativePath: entry.relativePath, sizeBytes: 0)
            }
            return .failed(failure(from: issue, path: absolute))
        }
        switch entry.kind {
        case .file:
            if let issue = FileSafetyValidator.verifyFileIdentity(
                absolutePath: absolute,
                expectedSize: entry.sizeBytes,
                expectedIdentity: entry.fileIdentity,
                allowPartial: true
            ) {
                if case .missing = issue, entry.fileIdentity == nil {
                    return .trashed(relativePath: entry.relativePath, sizeBytes: 0)
                }
                return .failed(failure(from: issue, path: absolute))
            }
        case .directory:
            if let issue = FileSafetyValidator.verifyDirectoryIdentity(absolutePath: absolute) {
                if case .missing = issue {
                    return .trashed(relativePath: entry.relativePath, sizeBytes: 0)
                }
                return .failed(failure(from: issue, path: absolute))
            }
            // Gate 1: never trash a directory that still contains anything.
            // Manifest children were handled first (leaf-first ordering), so a
            // remaining entry is unmanifested (or shared) and must survive.
            if let issue = FileSafetyValidator.verifyDirectoryEmpty(absolutePath: absolute) {
                if case .missing = issue {
                    return .trashed(relativePath: entry.relativePath, sizeBytes: 0)
                }
                return .failed(failure(from: issue, path: absolute))
            }
        }
        do {
            try trash.moveToTrash(at: absolute)
        } catch {
            let nsError = error as NSError
            return .failed(TrashItemFailure(
                code: "trash_failed",
                message: nsError.localizedDescription
            ))
        }
        return .trashed(relativePath: entry.relativePath, sizeBytes: entry.sizeBytes)
    }

    private func failure(from issue: FileSafetyValidator.Issue, path: String) -> TrashItemFailure {
        switch issue {
        case .symlink(let foundAt):
            return TrashItemFailure(
                code: "unsafe_symlink",
                message: "symlink refused at \(foundAt)"
            )
        case .missing:
            return TrashItemFailure(
                code: "missing",
                message: "item missing at \(path)"
            )
        case .wrongKind:
            return TrashItemFailure(
                code: "wrong_kind",
                message: "item kind mismatch at \(path)"
            )
        case .sizeMismatch(let expected, let actual):
            return TrashItemFailure(
                code: "size_mismatch",
                message: "size changed at \(path) (expected \(expected), actual \(actual))"
            )
        case .identityChanged:
            return TrashItemFailure(
                code: "identity_changed",
                message: "filesystem identity changed at \(path) since prepare"
            )
        case .notEmpty:
            return TrashItemFailure(
                code: "not_empty",
                message: "directory still contains items at \(path)"
            )
        case .permissionDenied(let foundAt):
            return TrashItemFailure(
                code: "permission_denied",
                message: "permission denied at \(foundAt)"
            )
        case .unavailableRoot(let foundAt):
            return TrashItemFailure(
                code: "unavailable_root",
                message: "payload root unavailable at \(foundAt)"
            )
        }
    }
}
