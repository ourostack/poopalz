import Foundation
import PoopalzCore
import UIKit

/// Gives iOS a copy of every drop that's waiting, so it goes when there's signal, even with the app asleep. The copy has the
/// drop's own key, so however many get through the API makes one drop and tells each pal once. Swiping the app away
/// is the one thing that takes the copies back.
@MainActor final class IPhoneSends: NSObject {
    /// How long the app's own try gets first.
    static let headStart: TimeInterval = 20

    private let request: (OutboxDrop) throws -> URLRequest
    /// iOS got an answer, whatever it was.
    private let answered: () async -> Void
    private var session: URLSession!
    private var wanted: [OutboxDrop]?
    private var matching: Task<Void, Never>?
    private var hearing: Task<Void, Never>?
    /// iOS woke the app for this, and wants to know when it's done.
    var woken: (() -> Void)?

    init(name: String = "com.poopalz.app.drops", request: @escaping (OutboxDrop) throws -> URLRequest, answered: @escaping () async -> Void) {
        (self.request, self.answered) = (request, answered)
        super.init()
        let how = URLSessionConfiguration.background(withIdentifier: name)
        how.timeoutIntervalForResource = Outbox.maxAge
        how.sessionSendsLaunchEvents = true
        session = URLSession(configuration: how, delegate: self, delegateQueue: .main)
    }

    /// Makes iOS's copies the same as what's waiting: adds what's new, and takes back what has gone or changed.
    func keep(_ drops: [OutboxDrop]) {
        wanted = drops
        guard matching == nil else { return }
        matching = Task {
            while let next = wanted {
                wanted = nil
                await match(next)
            }
            matching = nil
        }
    }

    private func match(_ drops: [OutboxDrop]) async {
        var missing: [String: OutboxDrop] = [:]
        for drop in drops { missing[Self.label(drop)] = drop }
        for task in await session.allTasks where task.state == .running || task.state == .suspended {
            if missing.removeValue(forKey: task.taskDescription ?? "") == nil { task.cancel() }
        }
        for (label, drop) in missing {
            guard let request = try? request(drop) else { continue }
            // A download, because iOS takes an upload in the background only from a file.
            let task = session.downloadTask(with: request)
            task.taskDescription = label
            task.earliestBeginDate = max(drop.nextAttempt, .now + (drop.attempts == 0 ? Self.headStart : 0))
            task.resume()
        }
    }

    /// The same until something your pals would get changes, such as a 🚨 that became something under the same key.
    static func label(_ drop: OutboxDrop) -> String {
        var drop = drop
        (drop.attempts, drop.nextAttempt) = (0, drop.at)
        let encoder = JSONEncoder.poopalz
        encoder.outputFormatting = .sortedKeys
        return (try? encoder.encode(drop)).map { String(decoding: $0, as: UTF8.self) } ?? drop.id
    }
}

extension IPhoneSends: URLSessionDownloadDelegate {
    nonisolated func urlSession(_ session: URLSession, downloadTask: URLSessionDownloadTask, didFinishDownloadingTo location: URL) {}

    nonisolated func urlSession(_ session: URLSession, task: URLSessionTask, didCompleteWithError error: (any Error)?) {
        if (error as? URLError)?.code == .cancelled { return }
        MainActor.assumeIsolated {
            let before = hearing
            hearing = Task {
                await before?.value
                await answered()
            }
        }
    }

    nonisolated func urlSessionDidFinishEvents(forBackgroundURLSession session: URLSession) {
        MainActor.assumeIsolated {
            let (hearing, done) = (hearing, woken)
            woken = nil
            Task {
                await hearing?.value
                done?()
            }
        }
    }
}

/// Time iOS gives the app to finish something after it leaves the screen: about half a minute.
@MainActor final class ExtraTime {
    private var id = UIBackgroundTaskIdentifier.invalid

    init() { id = UIApplication.shared.beginBackgroundTask { [weak self] in self?.end() } }

    func end() {
        guard id != .invalid else { return }
        UIApplication.shared.endBackgroundTask(id)
        id = .invalid
    }
}
