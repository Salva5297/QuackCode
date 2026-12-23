import Foundation

extension AppModel {
    func gitToken(for host: GitHost) -> String {
        Keychain.load(account: host.keychainAccount)
    }

    func checkGitHost(
        provider: GitProvider,
        baseURL: String,
        token: String
    ) async -> Result<GitAccount, GitError> {
        let normalized: String
        switch GitHostURL.validate(baseURL) {
        case .success(let value):
            normalized = value
        case .failure(let error):
            return .failure(error)
        }

        let candidate = GitHost(name: "", provider: provider, baseURL: normalized)
        return await GitAPIClient(host: candidate, token: token).check()
    }

    @discardableResult
    func addGitHost(
        name: String,
        provider: GitProvider,
        baseURL: String,
        token: String,
        account: GitAccount
    ) -> GitHost? {
        let normalized: String
        switch GitHostURL.validate(baseURL) {
        case .success(let value):
            normalized = value
        case .failure:
            return nil
        }

        let candidate = GitHost(
            name: name.trimmingCharacters(in: .whitespacesAndNewlines),
            provider: provider,
            baseURL: normalized,
            account: account.login,
            accountName: account.name,
            isDemo: false,
            lastUsed: Date()
        )
        let (updated, id) = GitHostStore.upsert(candidate, in: gitHosts)
        guard let saved = updated.first(where: { $0.id == id }) else { return nil }

        if !saved.isDemo {
            gitDemoTransports.removeValue(forKey: saved.id)
        }
        if token.isEmpty {
            Keychain.delete(account: saved.keychainAccount)
        } else {
            Keychain.save(token, account: saved.keychainAccount)
        }

        gitHosts = updated
        GitHostStore.save(updated)
        gitHostErrors.removeValue(forKey: saved.id)
        if activeGitHostID == nil || !updated.contains(where: { $0.id == activeGitHostID }) {
            activeGitHostID = saved.id
            GitHostStore.saveActiveID(saved.id)
        }
        return saved
    }

    func removeGitHost(id: UUID) {
        guard let host = gitHosts.first(where: { $0.id == id }) else { return }
        Keychain.delete(account: host.keychainAccount)
        gitDemoTransports.removeValue(forKey: id)
        let previous = gitHosts
        let updated = GitHostStore.remove(id: id, from: previous)
        let nextActive = GitHostStore.activeID(afterRemoving: id, from: previous, current: activeGitHostID)
        gitHosts = updated
        activeGitHostID = nextActive
        GitHostStore.save(updated)
        GitHostStore.saveActiveID(nextActive)
        gitHostErrors.removeValue(forKey: id)
        if gitConsoleHostID == id {
            gitConsoleHostID = nil
        }
    }

    func refreshGitHost(id: UUID) async {
        guard let host = gitHosts.first(where: { $0.id == id }) else { return }
        if host.isDemo {
            gitHostErrors.removeValue(forKey: id)
            return
        }
        let token = gitToken(for: host)
        let result = await GitAPIClient(host: host, token: token).check()
        switch result {
        case .success(let account):
            gitHostErrors.removeValue(forKey: id)
            guard let index = gitHosts.firstIndex(where: { $0.id == id }) else { return }
            gitHosts[index].account = account.login
            gitHosts[index].accountName = account.name
            gitHosts[index].lastUsed = Date()
            GitHostStore.save(gitHosts)
        case .failure(let error):
            gitHostErrors[id] = error
        }
    }

    /// Command-line tokens for real hosts only. Demo hosts never read the Keychain;
    /// the executor uses the fixed "demo" token for them.
    func gitTokens(for hosts: [GitHost]) -> [UUID: String] {
        var tokens: [UUID: String] = [:]
        for host in hosts where !host.isDemo {
            tokens[host.id] = gitToken(for: host)
        }
        return tokens
    }

    /// One cached in-memory demo transport per demo host id, seeded fresh on first use.
    func gitDemoTransport(for host: GitHost) -> GitDemoTransport {
        if let existing = gitDemoTransports[host.id] {
            return existing
        }
        let created = GitDemoFixtures.transport(provider: host.provider)
        gitDemoTransports[host.id] = created
        return created
    }

    /// Demo hosts use their cached fixture transport; real hosts use URLSession.
    func gitTransport(for host: GitHost) -> any GitHTTPTransport {
        if host.isDemo {
            return gitDemoTransport(for: host)
        }
        return URLSessionGitHTTPTransport()
    }

    /// Adds or reuses the provider's demo host (no token, no check) and makes it active.
    @discardableResult
    func addDemoGitHost(provider: GitProvider) -> GitHost {
        if let existing = gitHosts.first(where: { $0.isDemo && $0.provider == provider }) {
            Keychain.delete(account: existing.keychainAccount)
            gitHostErrors.removeValue(forKey: existing.id)
            activeGitHostID = existing.id
            GitHostStore.saveActiveID(existing.id)
            return existing
        }
        let demo = GitDemoFixtures.host(provider: provider)
        Keychain.delete(account: demo.keychainAccount)
        let updated = gitHosts + [demo]
        gitHosts = updated
        GitHostStore.save(updated)
        gitHostErrors.removeValue(forKey: demo.id)
        activeGitHostID = demo.id
        GitHostStore.saveActiveID(demo.id)
        return demo
    }
}
