import Foundation

/// Installs and removes the local demo endpoint/sample conversation while
/// leaving real local endpoints and conversations untouched.
enum LocalDemo {
    static func install(
        baseURL: String,
        endpoints: inout [LocalEndpoint],
        conversations: inout [LocalConversation]
    ) {
        guard let normalized = LocalEndpointURL.normalize(baseURL) else { return }

        endpoints.removeAll { $0.isDemo && $0.id != DemoLocalFixtures.demoEndpointID }
        let demoEndpoint = LocalEndpoint(
            id: DemoLocalFixtures.demoEndpointID,
            name: "",
            kind: .openAICompatible,
            baseURL: normalized,
            isDemo: true
        )
        if let index = endpoints.firstIndex(where: { $0.id == DemoLocalFixtures.demoEndpointID }) {
            endpoints[index] = demoEndpoint
        } else {
            endpoints.append(demoEndpoint)
        }

        if let index = conversations.firstIndex(where: { $0.id == DemoLocalFixtures.sampleConversationID }) {
            conversations[index].endpointID = DemoLocalFixtures.demoEndpointID
        } else {
            conversations.append(DemoLocalFixtures.sampleConversation())
        }
    }

    static func cleanup(
        endpoints: inout [LocalEndpoint],
        conversations: inout [LocalConversation]
    ) {
        endpoints.removeAll { $0.isDemo }
        conversations.removeAll { $0.id == DemoLocalFixtures.sampleConversationID }
    }
}
