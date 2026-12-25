// Sources/CheZoteroMCPCore/LoadedOnce.swift

/// A value that takes long to load. All who ask for it while it is loading wait for the same one. When loading fails, they
/// all get the error, and who asks after that starts again.
actor LoadedOnce<Value: Sendable> {
    private var loading: Task<Value, Error>?

    func value(_ load: @Sendable @escaping () async throws -> Value) async throws -> Value {
        if let loading { return try await loading.value }
        let task = Task { try await load() }
        loading = task
        do {
            return try await task.value
        } catch {
            loading = nil
            throw error
        }
    }
}
