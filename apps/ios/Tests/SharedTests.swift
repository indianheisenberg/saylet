import XCTest
@testable import Saylet

final class SharedTests: XCTestCase {
    private func bridge() -> Bridge {
        Bridge(folder: FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString), group: "test.\(UUID())")
    }

    func testSpacing() {
        XCTAssertEqual(Typing.joined("hello", after: nil), "hello")
        XCTAssertEqual(Typing.joined("hello", after: "Hi"), " hello")
        XCTAssertEqual(Typing.joined("hello", after: "Hi "), "hello")
        XCTAssertEqual(Typing.joined("hello", after: "("), "hello")
        XCTAssertEqual(Typing.joined("\nhello", after: "Hi"), "\nhello")
        XCTAssertEqual(Typing.joined("नमस्ते", after: "है।"), " नमस्ते")
        XCTAssertEqual(Typing.joined("你好", after: "好"), "你好")
    }

    func testSentences() {
        XCTAssertTrue(Typing.startsSentence(after: nil))
        XCTAssertTrue(Typing.startsSentence(after: "Done. "))
        XCTAssertFalse(Typing.startsSentence(after: "Done."))
        XCTAssertFalse(Typing.startsSentence(after: "and "))
        XCTAssertTrue(Typing.endsWord("and "))
        XCTAssertFalse(Typing.endsWord("and. "))
    }

    func testATextIsHandedOverOnce() {
        let b = bridge()
        b.deliver(.init(text: "hello"))
        XCTAssertTrue(b.hasResult)
        XCTAssertEqual(b.claimResult()?.text, "hello")
        XCTAssertNil(b.claimResult())
        XCTAssertFalse(b.hasResult)
    }

    func testAnOldCommandIsStale() {
        var c = Bridge.Command(action: .start)
        XCTAssertTrue(c.isFresh())
        c.at = Date().addingTimeInterval(-60)
        XCTAssertFalse(c.isFresh())
    }

    func testSignalsArrive() {
        let b = bridge(), heard = expectation(description: "signal")
        let l = b.listen(for: .status) { heard.fulfill() }
        b.write(.init(phase: .recording))
        wait(for: [heard], timeout: 5)
        XCTAssertEqual(b.status.phase, .recording)
        withExtendedLifetime(l) {}
    }

    /// The built-in English model, read from inside the app, understands a real recording and keeps it in the history.
    func testTranscribesOnThisDevice() throws {
        let name = "test.\(UUID())"
        let p = Preferences(group: name)
        defer { p.store.removePersistentDomain(forName: name) }
        p.languages = ["en"]
        p.corrections = [Replacement(heard: "fellow Americans", written: "friends")]
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        let t = Transcriber(shared: folder, small: true)
        let wav = try XCTUnwrap(Bundle(for: Self.self).path(forResource: "jfk", ofType: "wav"))
        let pcm = try XCTUnwrap(TestAudio.read(wav)), done = expectation(description: "text")
        t.begin(p)
        for i in stride(from: 0, to: pcm.count, by: 1600) { t.push(Array(pcm[i..<min(pcm.count, i + 1600)])) }
        t.finish(save: true) { result, report in
            let text = (try? result.get().text) ?? "\(result)"
            XCTAssertTrue(text.lowercased().contains("ask not what your country can do for you"), text)
            XCTAssertTrue(text.contains("friends"), text)
            XCTAssertEqual(report.spokenSeconds, 11, accuracy: 0.5)
            print("report: \(report)")
            done.fulfill()
        }
        wait(for: [done], timeout: 60)
        XCTAssertEqual(try t.history.list("country", limit: 10).count, 1)
        XCTAssertGreaterThan(try t.history.stats().words, 10)
        try t.history.deleteAll()
        XCTAssertTrue(try t.history.list("", limit: 10).isEmpty)
    }

    func testEnglishAndHindiAreBuiltIn() throws {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        let core = Core(models: ModelFolder.prepare(in: folder), small: true)
        XCTAssertTrue(try core.missing(["en", "hi"]).isEmpty)
        XCTAssertFalse(try core.missing(["ja"]).isEmpty)
    }

    func testSnippetsReachTheCoreOnePerLine() {
        let p = Preferences(group: "test.\(UUID())")
        p.words = ["Saylet"]
        p.snippets = [Replacement(heard: "my address", written: "1 Main St\nDelhi")]
        XCTAssertEqual(p.engineText, "Saylet\nmy address => 1 Main St\\nDelhi")
    }
}
