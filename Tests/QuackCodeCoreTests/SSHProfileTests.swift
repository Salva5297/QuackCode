import XCTest
@testable import QuackCodeCore

final class SSHProfileTests: XCTestCase {
    func testParsesIpUserAndDefaultPort() throws {
        let profile = try SSHProfile.parse(
            host: " 0.0.0.0 ",
            port: "",
            username: " usuario "
        ).get()
        XCTAssertEqual(profile.host, "0.0.0.0")
        XCTAssertEqual(profile.username, "usuario")
        XCTAssertEqual(profile.port, 22)
        XCTAssertEqual(profile.displayName, "usuario@0.0.0.0")
        XCTAssertEqual(profile.keychainAccount, "ssh-\(profile.id.uuidString)")
    }

    func testParsesCustomPort() throws {
        let profile = try SSHProfile.parse(
            host: "0.0.0.0",
            port: "2222",
            username: "usuario"
        ).get()
        XCTAssertEqual(profile.port, 2222)
        XCTAssertEqual(profile.displayName, "usuario@0.0.0.0:2222")
    }

    func testParsesHostName() throws {
        let profile = try SSHProfile.parse(
            host: "equipo.local",
            username: "usuario"
        ).get()
        XCTAssertEqual(profile.host, "equipo.local")
    }

    func testEmptyHostFails() {
        XCTAssertEqual(SSHProfile.parse(host: " ", username: "usuario").failure, .emptyHost)
    }

    func testEmptyUserFails() {
        XCTAssertEqual(SSHProfile.parse(host: "0.0.0.0", username: "").failure, .emptyUser)
    }

    func testWhitespaceInHostOrUserFails() {
        XCTAssertEqual(
            SSHProfile.parse(host: "0.0.0.0 equipo", username: "usuario").failure,
            .invalidHost
        )
        XCTAssertEqual(
            SSHProfile.parse(host: "0.0.0.0", username: "usuario equipo").failure,
            .invalidUser
        )
    }

    func testInvalidPortsFail() {
        for port in ["0", "65536", "22a", "-1", "2 2"] {
            XCTAssertEqual(
                SSHProfile.parse(host: "0.0.0.0", port: port, username: "usuario").failure,
                .invalidPort,
                port
            )
        }
    }

    func testSSHTabRoundTrip() throws {
        let profile = SSHProfile(host: "0.0.0.0", port: 2222, username: "usuario")
        let tab = Tab.ssh(profile: profile)
        let data = try JSONEncoder().encode(tab)
        let decoded = try JSONDecoder().decode(Tab.self, from: data)
        XCTAssertEqual(decoded, tab)
        XCTAssertEqual(decoded.sshProfile, profile)
        XCTAssertEqual(decoded.kind, .ssh)
        XCTAssertEqual(decoded.iconName, "network")
    }

    func testTabItemKeepsSSHProfile() throws {
        let profile = SSHProfile(host: "0.0.0.0", username: "usuario")
        let item = TabItem(tab: .ssh(profile: profile))
        let data = try JSONEncoder().encode(item)
        let decoded = try JSONDecoder().decode(TabItem.self, from: data)
        XCTAssertEqual(decoded, item)
        XCTAssertEqual(decoded.tab.sshProfile, profile)
    }

    func testOldTabItemsStillDecode() throws {
        let data = Data("""
        {"id":"\(UUID().uuidString)","tab":{"kind":"terminal","ptyID":"pty_1","cwd":"/tmp"}}
        """.utf8)
        let decoded = try JSONDecoder().decode(TabItem.self, from: data)
        XCTAssertEqual(decoded.tab, .terminal(ptyID: "pty_1", cwd: "/tmp"))
    }

    func testStoreSavesAndLoadsSSHServers() {
        let defaults = Fixture.defaults()
        let profile = SSHProfile(host: "0.0.0.0", port: 2222, username: "usuario")
        SSHProfileStore.save([profile], defaults: defaults)
        XCTAssertEqual(SSHProfileStore.load(defaults: defaults), [profile])
    }

    func testStoreUpsertKeepsIdForSameAddressAndUser() {
        let defaults = Fixture.defaults()
        let first = SSHProfile(host: "equipo.local", port: 2222, username: "usuario")
        let stored = SSHProfileStore.upsert(first, defaults: defaults)

        let again = SSHProfile(host: "EQUIPO.LOCAL", port: 2222, username: "usuario")
        let updated = SSHProfileStore.upsert(again, defaults: defaults)
        XCTAssertEqual(updated.id, stored.id)
        XCTAssertEqual(updated.host, "EQUIPO.LOCAL")
        XCTAssertEqual(SSHProfileStore.load(defaults: defaults), [updated])

        let edited = SSHProfile(
            id: stored.id,
            host: "0.0.0.0",
            port: 2222,
            username: "usuario"
        )
        let changed = SSHProfileStore.upsert(edited, defaults: defaults)
        XCTAssertEqual(changed.id, stored.id)
        XCTAssertEqual(changed.host, "0.0.0.0")
        XCTAssertEqual(SSHProfileStore.load(defaults: defaults), [changed])
    }

    func testStoreUpsertUpdatesByIdAndAddsAnother() {
        let defaults = Fixture.defaults()
        let first = SSHProfile(host: "0.0.0.0", username: "usuario")
        let second = SSHProfile(host: "equipo.local", username: "usuario")
        SSHProfileStore.upsert(first, defaults: defaults)
        let added = SSHProfileStore.upsert(second, defaults: defaults)
        XCTAssertEqual(SSHProfileStore.load(defaults: defaults), [first, added])

        let edited = SSHProfile(
            id: first.id,
            host: "0.0.0.0",
            port: 2200,
            username: "usuario"
        )
        SSHProfileStore.upsert(edited, defaults: defaults)
        XCTAssertEqual(SSHProfileStore.load(defaults: defaults), [edited, added])
    }

    func testStoreRemovesSSHServer() {
        let defaults = Fixture.defaults()
        let first = SSHProfile(host: "0.0.0.0", username: "usuario")
        let second = SSHProfile(host: "equipo.local", username: "usuario")
        SSHProfileStore.save([first, second], defaults: defaults)
        SSHProfileStore.remove(id: first.id, defaults: defaults)
        XCTAssertEqual(SSHProfileStore.load(defaults: defaults), [second])
    }
}

private extension Result where Failure == SSHProfileError {
    var failure: SSHProfileError? {
        if case .failure(let error) = self { return error }
        return nil
    }
}
