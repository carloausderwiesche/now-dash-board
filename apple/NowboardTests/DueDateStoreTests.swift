// Setting and removing a task's due date through the board's store, against a temporary Tasks folder.

#if os(macOS)
    import Foundation
    import NowboardKit
    import Testing

    @testable import Nowboard

    @MainActor
    private func makeStore(_ files: [String: String]) async throws -> (BoardStore, URL) {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent("nowboard-duestore-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        for (name, text) in files { try text.write(to: dir.appendingPathComponent(name), atomically: true, encoding: .utf8) }
        let store = BoardStore(testFolder: dir)
        await store.reload()
        return (store, dir)
    }

    private func suggested(order: Int, due: String? = nil) -> String {
        "---\nstatus: suggested\narea: work\norder: \(order)\n" + (due.map { "due: \($0)\n" } ?? "") + "---\n"
    }

    @MainActor @Test func aDateCanBeSetChangedAndRemovedAndIsWrittenToTheFile() async throws {
        let (store, dir) = try await makeStore(["Pay rent.md": suggested(order: 1)])
        defer { try? FileManager.default.removeItem(at: dir) }
        store.setDue("Pay rent.md", to: "2026-12-02")
        await store.waitForWrites()
        #expect(store.task("Pay rent.md")?.due == "2026-12-02")
        #expect(try String(contentsOf: dir.appendingPathComponent("Pay rent.md"), encoding: .utf8).contains("due: 2026-12-02"))
        store.setDue("Pay rent.md", to: "2026-12-09")
        await store.waitForWrites()
        #expect(store.task("Pay rent.md")?.due == "2026-12-09")
        store.setDue("Pay rent.md", to: nil)
        await store.waitForWrites()
        #expect(store.task("Pay rent.md")?.due == nil)
        #expect(!(try String(contentsOf: dir.appendingPathComponent("Pay rent.md"), encoding: .utf8).contains("due")))
    }

    @MainActor @Test func somethingThatIsNotADateIsIgnored() async throws {
        let (store, dir) = try await makeStore(["Pay rent.md": suggested(order: 1, due: "2026-12-02")])
        defer { try? FileManager.default.removeItem(at: dir) }
        store.setDue("Pay rent.md", to: "tomorrow")
        store.setDue("Pay rent.md", to: "2026-02-30")
        store.setDue("Missing.md", to: "2026-12-05")  // no such task: nothing happens
        await store.waitForWrites()
        #expect(store.task("Pay rent.md")?.due == "2026-12-02")
    }

    @MainActor @Test func movingADatedTaskKeepsItsDate() async throws {
        let (store, dir) = try await makeStore(["Pay rent.md": suggested(order: 1, due: "2026-12-02")])
        defer { try? FileManager.default.removeItem(at: dir) }
        store.moveToTop("Pay rent.md", of: .today)
        await store.waitForWrites()
        #expect(store.task("Pay rent.md")?.status == .today && store.task("Pay rent.md")?.due == "2026-12-02")
        store.finish("Pay rent.md")
        try await Task.sleep(for: .milliseconds(1500))
        await store.waitForWrites()
        let text = try String(contentsOf: dir.appendingPathComponent("Pay rent.md"), encoding: .utf8)
        #expect(text.contains("due: 2026-12-02"))  // finishing doesn't drop it
    }

    @MainActor @Test func theSuggestedListShowsDatedTasksFirstSoonestFirst() async throws {
        let (store, dir) = try await makeStore([
            "A undated.md": suggested(order: 1), "B later.md": suggested(order: 2, due: "2026-12-20"),
            "C soon.md": suggested(order: 3, due: "2026-12-01"), "D undated.md": suggested(order: 4),
        ])
        defer { try? FileManager.default.removeItem(at: dir) }
        #expect(store.lists.suggested.map(\.id) == ["C soon.md", "B later.md", "A undated.md", "D undated.md"])
    }
#endif
