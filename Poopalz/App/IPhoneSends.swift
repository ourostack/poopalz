import Foundation
import PoopalzCore
import UIKit

/// Gives iOS a copy of the drop that has waited longest, so it goes when there's signal, even with the app asleep. Then iOS
/// wakes the app, which sends the rest. The copy has the drop's own key, so however many get through the API makes one drop
/// and tells each pal once. Swiping the app away is the one thing that takes the copy back.
@MainActor final class IPhoneSends: NSObject {
    /// How long the app's own try gets first.
    static let headStart: TimeInterval = 20

    private struct Copy {
        var drop: OutboxDrop
        var request: URLRequest
    }

    private let request: @MainActor (OutboxDrop) throws -> URLRequest
    /// iOS is done with one, whatever came of it. Has the drop's label, and the API's answer if it took it.
    private let answered: @MainActor (String, Data?) async -> Void
    private var answers: [Int: Data] = [:]
    private var session: URLSession!
    private var wanted: [String: Copy]?
    private var matching: Task<Void, Never>?
    private var hearing: Task<Void, Never>?
    /// iOS woke the app for this, and wants to know when it's done.
    var woken: (() -> Void)?

    init(name: String = "com.poopalz.app.drops", request: @escaping @MainActor (OutboxDrop) throws -> URLRequest, answered: @escaping @MainActor (String, Data?) async -> Void) {
        (self.request, self.answered) = (request, answered)
        super.init()
        let how = URLSessionConfiguration.background(withIdentifier: name)
        how.timeoutIntervalForResource = Outbox.maxAge
        how.sessionSendsLaunchEvents = true
        session = URLSession(configuration: how, delegate: self, delegateQueue: .main)
    }

    /// Makes iOS's copy the same as the first of what's waiting, and takes back one that has gone or changed.
    /// Only the first, as iOS sends several in any order, and a 🚨 would reach your pals before the poo that came before it.
    func keep(_ drops: [OutboxDrop]) {
        // Made now, while whoever is signed in is whose drops these are.
        var copies: [String: Copy] = [:]
        for drop in drops.prefix(1) { if let request = try? request(drop) { copies[Self.label(drop)] = Copy(drop: drop, request: request) } }
        wanted = copies
        guard matching == nil else { return }
        matching = Task {
            while let next = wanted {
                wanted = nil
                await match(next)
            }
            matching = nil
        }
    }

    /// Once this returns, iOS has only what it was last given.
    func settled() async { await matching?.value }

    private func match(_ copies: [String: Copy]) async {
        var missing = copies
        let tasks = await session.allTasks
        // It changed meanwhile, perhaps because they signed out. The newer one is next.
        guard wanted == nil else { return }
        for task in tasks where task.state == .running || task.state == .suspended {
            if missing.removeValue(forKey: task.taskDescription ?? "") == nil { task.cancel() }
        }
        for (label, copy) in missing {
            // A download, because iOS takes an upload in the background only from a file.
            let task = session.downloadTask(with: copy.request)
            task.taskDescription = label
            task.earliestBeginDate = max(copy.drop.nextAttempt, .now + (copy.drop.attempts == 0 ? Self.headStart : 0))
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
    nonisolated func urlSession(_ session: URLSession, downloadTask: URLSessionDownloadTask, didFinishDownloadingTo location: URL) {
        guard let status = (downloadTask.response as? HTTPURLResponse)?.statusCode, 200..<300 ~= status else { return }
        // The file goes as soon as this returns.
        let (id, answer) = (downloadTask.taskIdentifier, try? Data(contentsOf: location))
        MainActor.assumeIsolated { answers[id] = answer }
    }

    nonisolated func urlSession(_ session: URLSession, task: URLSessionTask, didCompleteWithError error: (any Error)?) {
        let (id, label, cancelled) = (task.taskIdentifier, task.taskDescription ?? "", (error as? URLError)?.code == .cancelled)
        MainActor.assumeIsolated {
            let answer = answers.removeValue(forKey: id)
            if cancelled { return }
            let before = hearing
            hearing = Task {
                await before?.value
                await answered(label, answer)
            }
        }
    }

    nonisolated func urlSessionDidFinishEvents(forBackgroundURLSession session: URLSession) {
        MainActor.assumeIsolated {
            let (hearing, done) = (hearing, woken)
            woken = nil
            Task {
                await hearing?.value
                // If it still didn't go, iOS has the next copy before the app sleeps again.
                await settled()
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
