import CoreLocation

/// Roughly where you are, for the map in your year. Asked for once a poo, and only once you've turned it on.
enum Whereabouts: Equatable {
    /// Latitude and longitude, to about a kilometre.
    case here([Double])
    case notAllowed
    case unknown

    /// The first time, iOS asks.
    @MainActor static func now() async -> Whereabouts {
        let session = CLServiceSession(authorization: .whenInUse)
        defer { session.invalidate() }
        return await withTaskGroup(of: Whereabouts.self) { group in
            group.addTask {
                do {
                    for try await update in CLLocationUpdate.liveUpdates() {
                        if update.authorizationDenied || update.authorizationDeniedGlobally { return .notAllowed }
                        if let place = update.location { return .here([place.coordinate.latitude, place.coordinate.longitude].map { ($0 * 100).rounded() / 100 }) }
                    }
                } catch {}
                return .unknown
            }
            // Long enough to read iOS's question.
            group.addTask {
                try? await Task.sleep(for: .seconds(30))
                return .unknown
            }
            defer { group.cancelAll() }
            return await group.next() ?? .unknown
        }
    }
}
