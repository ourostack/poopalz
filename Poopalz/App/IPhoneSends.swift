import Foundation
import PoopalzCore
import UIKit

/// Gives iOS a copy of the drop that has waited longest, so it goes when there's signal, even with the app asleep. Then iOS
/// wakes the app, which sends the rest. With Background App Refresh off it won't, so it gets them all. A copy has the
/// drop's own key, so however many get through the API makes one drop and tells each pal once. Swiping the app away
/// is the one thing that takes the copies back.
@MainActor final class IPhoneSends: NSObject {
    /// How long the app's own try gets first.
    static let headStart: TimeInterval = 20
    /// iOS keeps the copies under this, so it stays the same from one build to the next.
    static let name = "com.poopalz.app.drops"
    static let iOSWakesUs: @MainActor () -> Bool = { UIApplication.shared.backgroundRefreshStatus == .available }

    private struct Copy {
        var drop: OutboxDrop
        var request: URLRequest
    }

    private let request: @MainActor (OutboxDrop) throws -> URLRequest
    /// iOS is done with one, whatever came of it. Has the drop's label, and the API's answer if it took it.
    private let answered: @MainActor (String, Data?) async -> Void
    /// Whether iOS wakes the app once it has sent one.
    private let wakes: @MainActor () -> Bool
    private var given: [OutboxDrop]?
    private var answers: [Int: Data] = [:]
    private(set) var session: URLSession!
    private var wanted: [String: Copy]?
    private var matching: Task<Void, Never>?
    private var hearing: Task<Void, Never>?
    /// iOS woke the app for this, and wants to know when it's done.
    var woken: (() -> Void)?

    init(name: String = IPhoneSends.name, request: @escaping @MainActor (OutboxDrop) throws -> URLRequest, wakes: @escaping @MainActor () -> Bool = IPhoneSends.iOSWakesUs, answered: @escaping @MainActor (String, Data?) async -> Void) {
        (self.request, self.wakes, self.answered) = (request, wakes, answered)
        super.init()
        let how = URLSessionConfiguration.background(withIdentifier: name)
        how.timeoutIntervalForResource = Outbox.maxAge
        how.sessionSendsLaunchEvents = true
        session = URLSession(configuration: how, delegate: self, delegateQueue: .main)
        NotificationCenter.default.addObserver(self, selector: #selector(wakingChanged), name: UIApplication.backgroundRefreshStatusDidChangeNotification, object: nil)
    }

    @objc private func wakingChanged() { if let given { keep(given) } }

    /// Makes iOS's copies the same as what it should send: adds what's new, and takes back what has gone or changed.
    /// Only the first if it can be, as iOS sends several in any order, and a 🚨 would reach your pals before the poo that came before it.
    func keep(_ drops: [OutboxDrop]) {
        given = drops
        // Made now, while whoever is signed in is whose drops these are.
        var copies: [String: Copy] = [:]
        for drop in wakes() ? drops.prefix(1) : drops[...] { if let request = try? request(drop) { copies[Self.label(drop)] = Copy(drop: drop, request: request) } }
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
        var gone: [URLSessionTask] = []
        for task in tasks where task.state == .running || task.state == .suspended {
            if missing.removeValue(forKey: task.taskDescription ?? "") == nil {
                task.cancel()
                gone.append(task)
            }
        }
        for (label, copy) in missing {
            // A download, because iOS takes an upload in the background only from a file.
            let task = session.downloadTask(with: copy.request)
            task.taskDescription = label
            task.earliestBeginDate = max(copy.drop.nextAttempt, .now + (copy.drop.attempts == 0 ? Self.headStart : 0))
            task.resume()
        }
        // iOS still has one for a moment after `cancel`, usually a few milliseconds. Signing out waits for this, so never for long.
        let end = ContinuousClock.now + .seconds(5)
        while gone.contains(where: { $0.state != .completed }), .now < end { try? await Task.sleep(for: .milliseconds(5)) }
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
