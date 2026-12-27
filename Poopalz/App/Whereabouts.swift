import CoreLocation

/// Roughly where you are, for the map in your year. Asked for once a poo, and only once you've turned it on.
enum Whereabouts: Equatable {
    /// Latitude and longitude, to about a kilometre.
    case here([Double])
    case notAllowed
    case unknown

    /// iOS asks only if `asking`, from the switch. "Allow Once" runs out, and a poo is no time for questions.
    @MainActor static func now(asking: Bool) async -> Whereabouts {
        guard asking || CLLocationManager().authorizationStatus != .notDetermined else { return .notAllowed }
        let session = CLServiceSession(authorization: .whenInUse)
        defer { session.invalidate() }
        return await withTaskGroup(of: Whereabouts.self) { group in
            group.addTask {
                do {
                    for try await update in CLLocationUpdate.liveUpdates() {
                        if update.authorizationDenied || update.authorizationDeniedGlobally || update.authorizationRestricted { return .notAllowed }
                        if let place = update.location { return .here([place.coordinate.latitude, place.coordinate.longitude].map { ($0 * 100).rounded() / 100 }) }
                    }
                } catch {}
                return .unknown
            }
            // However long they take over iOS's question.
            group.addTask {
                repeat { try? await Task.sleep(for: .seconds(30)) } while !Task.isCancelled && CLLocationManager().authorizationStatus == .notDetermined
                return .unknown
            }
            defer { group.cancelAll() }
            return await group.next() ?? .unknown
        }
    }
}
