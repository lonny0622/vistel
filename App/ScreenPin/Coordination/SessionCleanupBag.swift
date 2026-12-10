@MainActor struct SessionCleanupBag {
    private var actions: [@MainActor () -> Void] = []

    mutating func add(_ action: @escaping @MainActor () -> Void) { actions.append(action) }

    mutating func run() {
        let pending = actions.reversed()
        actions.removeAll()
        for action in pending { action() }
    }
}
