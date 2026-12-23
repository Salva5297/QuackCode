import Foundation
import XCTest
@testable import QuackCodeCore

final class GitHostStoreTests: XCTestCase {
    private func host(
        id: UUID = UUID(),
        name: String = "",
        provider: GitProvider = .github,
        baseURL: String = "https://github.com",
        account: String? = nil,
        accountName: String? = nil,
        isDemo: Bool = false,
        lastUsed: Date? = nil
    ) -> GitHost {
        GitHost(
            id: id,
            name: name,
            provider: provider,
            baseURL: baseURL,
            account: account,
            accountName: accountName,
            isDemo: isDemo,
            lastUsed: lastUsed
        )
    }

    func testKeysAndEmptyDefault() {
        let defaults = Fixture.defaults()
        XCTAssertEqual(GitHostStore.storageKey, "opencode.git.hosts.v1")
        XCTAssertEqual(GitHostStore.activeKey, "opencode.git.active.v1")
        XCTAssertTrue(GitHostStore.load(defaults: defaults).isEmpty)
        XCTAssertNil(GitHostStore.loadActiveID(defaults: defaults))
    }

    func testRoundTripAndEncodedJSONHasNoTokenKey() throws {
        let defaults = Fixture.defaults()
        let id = UUID()
        let saved = host(
            id: id,
            name: "Work",
            provider: .gitlab,
            baseURL: "https://gitlab.example.com/gitlab",
            account: "bea",
            accountName: "Bea",
            isDemo: false,
            lastUsed: Date(timeIntervalSince1970: 1_700_000_000)
        )
        GitHostStore.save([saved], defaults: defaults)
        XCTAssertEqual(GitHostStore.load(defaults: defaults), [saved])

        let data = try XCTUnwrap(defaults.data(forKey: GitHostStore.storageKey))
        let json = try XCTUnwrap(String(data: data, encoding: .utf8))
        XCTAssertTrue(json.contains("\"baseURL\""))
        XCTAssertTrue(json.contains("\"provider\""))
        XCTAssertTrue(json.contains("\"account\""))
        XCTAssertFalse(json.contains("\"token\""), "El JSON guardado no debe tener una clave token")
        XCTAssertFalse(json.contains("\"apiKey\""), "El JSON guardado no debe tener una clave apiKey")
    }

    func testTolerantDecode() throws {
        let id = UUID()
        let withProvider = Data(#"{"id":"\#(id.uuidString)","name":"Work","provider":"gitlab","baseURL":"https://gitlab.example.com/gitlab","account":"bea","accountName":"Bea","isDemo":false}"#.utf8)
        let decoded = try JSONDecoder().decode(GitHost.self, from: withProvider)
        XCTAssertEqual(decoded.id, id)
        XCTAssertEqual(decoded.name, "Work")
        XCTAssertEqual(decoded.provider, .gitlab)
        XCTAssertEqual(decoded.baseURL, "https://gitlab.example.com/gitlab")
        XCTAssertEqual(decoded.account, "bea")
        XCTAssertEqual(decoded.accountName, "Bea")
        XCTAssertFalse(decoded.isDemo)
        XCTAssertNil(decoded.lastUsed)

        let minimalID = UUID()
        let minimal = Data(#"{"id":"\#(minimalID.uuidString)","baseURL":"https://github.com"}"#.utf8)
        let minimalHost = try JSONDecoder().decode(GitHost.self, from: minimal)
        XCTAssertEqual(minimalHost.id, minimalID)
        XCTAssertEqual(minimalHost.provider, .github)
        XCTAssertEqual(minimalHost.name, "")
        XCTAssertEqual(minimalHost.baseURL, "https://github.com")
        XCTAssertNil(minimalHost.account)
        XCTAssertNil(minimalHost.accountName)
        XCTAssertFalse(minimalHost.isDemo)
        XCTAssertNil(minimalHost.lastUsed)

        let defaults = Fixture.defaults()
        let array = "[\(String(decoding: withProvider, as: UTF8.self)),\(String(decoding: minimal, as: UTF8.self))]"
        defaults.set(Data(array.utf8), forKey: GitHostStore.storageKey)
        let loaded = GitHostStore.load(defaults: defaults)
        XCTAssertEqual(loaded.count, 2)
        XCTAssertEqual(loaded[0].id, id)
        XCTAssertEqual(loaded[0].provider, .gitlab)
        XCTAssertEqual(loaded[1].id, minimalID)
        XCTAssertEqual(loaded[1].provider, .github)
        XCTAssertEqual(loaded[1].name, "")
    }

    func testUpsertKeepsIDForSameProviderAndBaseURL() {
        let originalID = UUID()
        let oldDate = Date(timeIntervalSince1970: 1_700_000_000)
        let original = host(
            id: originalID,
            name: "Old",
            baseURL: "https://github.com",
            account: "ana",
            accountName: "Ana",
            lastUsed: oldDate
        )

        let candidate = host(
            name: "  New  ",
            baseURL: "GitHub.com/",
            account: "bea",
            accountName: "Bea",
            lastUsed: oldDate.addingTimeInterval(100)
        )
        let updated = GitHostStore.upsert(candidate, in: [original])
        XCTAssertEqual(updated.id, originalID)
        XCTAssertEqual(updated.hosts.count, 1)
        XCTAssertEqual(updated.hosts[0].id, originalID)
        XCTAssertEqual(updated.hosts[0].name, "New")
        XCTAssertEqual(updated.hosts[0].baseURL, "https://github.com")
        XCTAssertEqual(updated.hosts[0].account, "bea")
        XCTAssertEqual(updated.hosts[0].accountName, "Bea")
        XCTAssertEqual(updated.hosts[0].lastUsed, candidate.lastUsed)

        // nil account + nil accountName keep the existing values; nil lastUsed keeps the old date.
        let keep = GitHostStore.upsert(
            host(name: "Kept", baseURL: "https://github.com"),
            in: updated.hosts
        )
        XCTAssertEqual(keep.hosts.count, 1)
        XCTAssertEqual(keep.id, originalID)
        XCTAssertEqual(keep.hosts[0].account, "bea")
        XCTAssertEqual(keep.hosts[0].accountName, "Bea")
        XCTAssertEqual(keep.hosts[0].lastUsed, candidate.lastUsed)

        // Non-nil account replaces only account; nil accountName keeps the old one.
        let accountOnly = GitHostStore.upsert(
            host(name: "Kept", baseURL: "https://github.com", account: "ce"),
            in: keep.hosts
        )
        XCTAssertEqual(accountOnly.hosts[0].account, "ce")
        XCTAssertEqual(accountOnly.hosts[0].accountName, "Bea")

        // nil account keeps the old one; non-nil accountName replaces only accountName.
        let nameOnly = GitHostStore.upsert(
            host(name: "Kept", baseURL: "https://github.com", accountName: "Ce"),
            in: accountOnly.hosts
        )
        XCTAssertEqual(nameOnly.hosts[0].account, "ce")
        XCTAssertEqual(nameOnly.hosts[0].accountName, "Ce")

        // nil + nil on a host whose fields are nil stays nil; isDemo follows the candidate.
        let bare = GitHostStore.upsert(
            host(name: "Bare", baseURL: "https://github.com", isDemo: true),
            in: nameOnly.hosts
        )
        XCTAssertEqual(bare.hosts.count, 1)
        XCTAssertTrue(bare.hosts[0].isDemo)

        // Different provider / scheme / port / path / host append with a new id.
        let appends: [GitHost] = [
            host(name: "GitLab same URL", provider: .gitlab, baseURL: "https://github.com"),
            host(name: "Plain http", baseURL: "http://github.com"),
            host(name: "Explicit port", baseURL: "https://github.com:443"),
            host(name: "Path", baseURL: "https://github.com/path"),
            host(name: "Other host", baseURL: "https://github.example.com")
        ]
        var current = [bare.hosts[0]]
        for candidateHost in appends {
            let countBefore = current.count
            let result = GitHostStore.upsert(candidateHost, in: current)
            XCTAssertEqual(result.hosts.count, countBefore + 1, "Debe añadir \(candidateHost.name)")
            XCTAssertEqual(result.id, candidateHost.id)
            XCTAssertNotEqual(result.id, originalID)
            current = result.hosts
        }
        XCTAssertEqual(current.count, 6)
    }

    func testRemoveAndActiveFallback() {
        let a = host(name: "A", baseURL: "https://a.example.com")
        let b = host(name: "B", baseURL: "https://b.example.com")
        let c = host(name: "C", baseURL: "https://c.example.com")
        let hosts = [a, b, c]

        XCTAssertEqual(GitHostStore.remove(id: b.id, from: hosts), [a, c])
        XCTAssertEqual(GitHostStore.remove(id: UUID(), from: hosts), hosts)
        XCTAssertEqual(GitHostStore.activeID(afterRemoving: b.id, from: hosts, current: b.id), a.id)
        XCTAssertEqual(GitHostStore.activeID(afterRemoving: b.id, from: hosts, current: c.id), c.id)
        XCTAssertEqual(GitHostStore.activeID(afterRemoving: c.id, from: hosts, current: b.id), b.id)
        XCTAssertEqual(GitHostStore.activeID(afterRemoving: b.id, from: hosts, current: nil), a.id)
        XCTAssertEqual(GitHostStore.activeID(afterRemoving: b.id, from: hosts, current: UUID()), a.id)
        XCTAssertNil(GitHostStore.activeID(afterRemoving: c.id, from: [c], current: c.id))
        XCTAssertNil(GitHostStore.activeID(afterRemoving: c.id, from: [c], current: nil))
    }

    func testActiveIDSaveAndClear() {
        let defaults = Fixture.defaults()
        let id = UUID()
        GitHostStore.saveActiveID(id, defaults: defaults)
        XCTAssertEqual(GitHostStore.loadActiveID(defaults: defaults), id)
        GitHostStore.saveActiveID(nil, defaults: defaults)
        XCTAssertNil(GitHostStore.loadActiveID(defaults: defaults))
        defaults.set("not-a-uuid", forKey: GitHostStore.activeKey)
        XCTAssertNil(GitHostStore.loadActiveID(defaults: defaults))
    }

    func testHostDisplayNameKeychainAccountAndAPIBase() {
        let id = UUID()
        let named = host(id: id, name: "  Work  ", baseURL: "https://github.com")
        XCTAssertEqual(named.displayName, "Work")
        XCTAssertEqual(named.keychainAccount, "git-\(id.uuidString)")

        let unnamed = host(name: "  ", baseURL: "https://github.com/")
        XCTAssertEqual(unnamed.displayName, "github.com")

        XCTAssertEqual(
            host(provider: .github, baseURL: "github.com").apiBaseURL()?.absoluteString,
            "https://api.github.com"
        )
        XCTAssertEqual(
            host(provider: .gitlab, baseURL: "https://gitlab.example.com/gitlab").apiBaseURL()?.absoluteString,
            "https://gitlab.example.com/gitlab/api/v4"
        )
    }
}
