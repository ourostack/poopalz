import Foundation
@testable import OuroApp
import Testing

/// Ouro's store, which keeps things for the shared pages, opens every file today's app saved, and keeps its name
/// and bytes when it saves it again, so today's app still finds everything. A page that writes a file itself needs its
/// own test of what it wrote. Settings and keys wait for
/// https://github.com/ourostack/ouro-ui-apple/issues/991 and https://github.com/ourostack/ouro-ui-apple/issues/992.
@MainActor struct SavedSetsBothWaysTests {
    @Test(arguments: SavedSetsTests.sets) func theSharedStoreOpensEveryFileAndTodaysAppOpensItsFiles(in set: String) async throws {
        let files = FileManager.default
        let place = SavedSetsTests.saved.appendingPathComponent(set), kept = place.appendingPathComponent("files")
        let phone = try SavedSetsTests.Phone(place)
        let names = try files.subpathsOfDirectory(atPath: kept.path).filter { name in
            var isFolder: ObjCBool = false
            return files.fileExists(atPath: kept.appendingPathComponent(name).path, isDirectory: &isFolder) && !isFolder.boolValue
        }
        try #require(!names.isEmpty)

        let own = files.temporaryDirectory.appendingPathComponent("poopalz.tests.\(UUID().uuidString)", isDirectory: true)
        defer { try? files.removeItem(at: own) }
        let store = OuroAppStorage(OuroAppStore(folder: own, files: phone.folder, keychainService: "com.poopalz.app.tests"))
        var opened: [String: Data] = [:]
        for name in names {
            let data = try store.fileData(name)
            #expect(try data == Data(contentsOf: kept.appendingPathComponent(name)), "\(name) isn't the same")
            opened[name] = data
        }

        // Only what the store saves is left for today's app to find.
        try files.removeItem(at: phone.folder)
        for (name, data) in opened { try store.writeFile(name, data, OuroAppSavePermit()) }
        for name in names {
            #expect(try Data(contentsOf: phone.folder.appendingPathComponent(name)) == Data(contentsOf: kept.appendingPathComponent(name)), "\(name) changed when it was saved again")
        }
        try await phone.findsEverything()
    }
}
