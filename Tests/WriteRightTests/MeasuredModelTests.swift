import XCTest
@testable import WriteRightCore

// How the model is recognised, and what belongs to it. No model is needed: the files are small ones made here.

final class MeasuredModelTests: XCTestCase {
    private var folder: URL!

    override func setUpWithError() throws {
        folder = FileManager.default.temporaryDirectory.appendingPathComponent("measured-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
    }

    override func tearDownWithError() throws { try FileManager.default.removeItem(at: folder) }

    /// A file of `count` bytes that differ from place to place.
    private func contents(_ count: Int, seed: UInt8 = 7) -> Data {
        Data((0..<count).map { UInt8(truncatingIfNeeded: $0 &* 31 &+ $0 >> 8) ^ seed })
    }

    private func write(_ data: Data, _ name: String) throws -> String {
        let url = folder.appendingPathComponent(name)
        try data.write(to: url)
        return url.path
    }

    private func mark(_ path: String) throws -> MeasuredModel.Mark {
        let bytes = try XCTUnwrap(ModelDownloader.fileSize(atPath: path))
        return MeasuredModel.Mark(name: (path as NSString).lastPathComponent, bytes: bytes, samples: try XCTUnwrap(MeasuredModel.sampleChecksum(ofFileAtPath: path, bytes: bytes)))
    }

    // MARK: Recognised by what is in the file

    func testTheFileCountsAndNotItsName() throws {
        let data = contents(9_000_000)
        let measured = try write(data, "a.gguf"), copy = try write(data, "some other name.gguf")
        var other = data
        other[4_500_000] ^= 1
        other[8_999_999] ^= 1
        let sameSize = try write(other, MeasuredModel.newest.filename)
        let longer = try write(data + Data([0]), "longer.gguf")
        let marks = [MeasuredModel.newest: [try mark(measured)]]

        XCTAssertEqual(MeasuredModel.recognise(atPath: measured, among: marks), .newest)
        XCTAssertEqual(MeasuredModel.recognise(atPath: copy, among: marks), .newest)
        XCTAssertNil(MeasuredModel.recognise(atPath: sameSize, among: marks), "the size and the name alone are not enough")
        XCTAssertNil(MeasuredModel.recognise(atPath: longer, among: marks))
        XCTAssertNil(MeasuredModel.recognise(atPath: folder.appendingPathComponent("gone.gguf").path, among: marks))
        XCTAssertNil(MeasuredModel.recognise(atPath: folder.path, among: marks), "a folder")
        XCTAssertNil(MeasuredModel.recognise(atPath: measured), "a file of this test is no model of ours")
    }

    /// The first and the last bytes and pieces all over the file are looked at.
    func testAChangeAtTheStartInTheMiddleOrAtTheEndIsSeen() throws {
        let data = contents(MeasuredModel.sampleCount * MeasuredModel.sampleBytes * 2)
        let marks = [MeasuredModel.newest: [try mark(try write(data, "a.gguf"))]]
        let step = (data.count - MeasuredModel.sampleBytes) / (MeasuredModel.sampleCount - 1)
        for place in [0, step * 20 + 5, step * 40 + 5, data.count - 1] {
            var changed = data
            changed[place] ^= 1
            XCTAssertNil(MeasuredModel.recognise(atPath: try write(changed, "\(place).gguf"), among: marks), "byte \(place)")
        }
    }

    /// The answer is remembered for a file, and not for a path: an update puts another file there.
    func testAFileThatIsReplacedIsReadAgain() throws {
        let data = contents(500_000)
        let path = try write(data, "model.gguf")
        let marks = [MeasuredModel.newest: [try mark(path)]]
        XCTAssertEqual(MeasuredModel.recognise(atPath: path, among: marks), .newest)
        try FileManager.default.removeItem(atPath: path)
        _ = try write(contents(500_000, seed: 9), "model.gguf")
        try FileManager.default.setAttributes([.modificationDate: Date(timeIntervalSinceNow: 5)], ofItemAtPath: path)
        XCTAssertNil(MeasuredModel.recognise(atPath: path, among: marks))
    }

    /// Each of the two signs of a new file is enough: the date of one written over, the number of one
    /// that was copied there with its old date.
    func testANewDateOrANewFileIsReadAgain() throws {
        let data = contents(500_000), old = Date(timeIntervalSince1970: 1_700_000_000)
        let path = try write(data, "model.gguf")
        let setDate = { (date: Date) in try FileManager.default.setAttributes([.modificationDate: date], ofItemAtPath: path) }
        try setDate(old)
        let marks = [MeasuredModel.newest: [try mark(path)]]
        XCTAssertEqual(MeasuredModel.recognise(atPath: path, among: marks), .newest)
        // Written over in place, with a later date
        let handle = try XCTUnwrap(FileHandle(forWritingAtPath: path))
        try handle.write(contentsOf: contents(500_000, seed: 9))
        try handle.close()
        try setDate(old.addingTimeInterval(1))
        XCTAssertNil(MeasuredModel.recognise(atPath: path, among: marks))
        // Another file with the date of the first one
        let copy = try write(contents(500_000, seed: 11), "copy.gguf")
        _ = try FileManager.default.replaceItemAt(URL(fileURLWithPath: path), withItemAt: URL(fileURLWithPath: copy))
        try setDate(old)
        XCTAssertNil(MeasuredModel.recognise(atPath: path, among: marks))
    }

    func testALinkIsTheFileItLeadsTo() throws {
        let path = try write(contents(500_000), "model.gguf"), link = folder.appendingPathComponent("link.gguf").path
        try FileManager.default.createSymbolicLink(atPath: link, withDestinationPath: path)
        XCTAssertEqual(MeasuredModel.recognise(atPath: link, among: [.newest: [try mark(path)]]), .newest)
    }

    func testEveryFileHasItsOwnMark() {
        let all = MeasuredModel.allCases.flatMap { MeasuredModel.marks[$0] ?? [] } + MeasuredModel.earlierFiles
        XCTAssertEqual(Set(all.map(\.samples)).count, all.count)
        XCTAssertTrue(all.allSatisfy { $0.samples.count == 64 && $0.samples.allSatisfy(\.isHexDigit) && $0.bytes > 100_000_000 })
    }

    /// Fails without: one of the parts a model is asked and checked with, for a case that is added later.
    func testTheModelHasItsLimitsAndItsNumbers() {
        XCTAssertEqual(MeasuredModel.newest, MeasuredModel.allCases.last)
        for model in MeasuredModel.allCases {
            XCTAssertEqual(MeasuredModel.marks[model]?.isEmpty, false, "\(model)")
            XCTAssertTrue(model.filename.hasSuffix(".gguf"))
        }
        // The download is the file that was entered last, under its name
        XCTAssertEqual(MeasuredModel.marks[.newest]?.last?.name, MeasuredModel.newest.filename)
        XCTAssertEqual(ModelDownloader.model?.sizeBytes, MeasuredModel.marks[.newest]?.last?.bytes)
        XCTAssertEqual(ModelDownloader.model?.sha256, MeasuredModel.wholeFile[.newest])
        XCTAssertEqual(
            ModelDownloader.model?.url.absoluteString,
            "https://github.com/YanivErel-code/writeright/releases/download/\(MeasuredModel.newest.release)/\(MeasuredModel.newest.filename)"
        )
    }

    /// The model of 1.3.8 and 1.3.9, as it was published: a Lite copy may have it for a long time.
    ///
    /// Fails with: any of its numbers changed, or the limits of another one.
    func testTheModelBeforeIsWhatItWas() {
        let model = MeasuredModel.compactReader
        XCTAssertEqual(MeasuredModel.marks[model], [.init(
            name: "writeright-qwen3-0.6b-v2.gguf", bytes: 277_922_944, samples: "d1e38a0cc61ffa3dcd48d3f17bb49b4a0ec558e592313a38b7b9ed9dbcc989d1"
        )])
        XCTAssertEqual(MeasuredModel.wholeFile[model], "217207d3e2ad3f91b14489f834d5531c7a2be62a525fa7dec1d9983e1fbc56c5")
        XCTAssertEqual([model.filename, model.release, model.name], ["writeright-qwen3-0.6b-v2.gguf", "model-reader-2", MeasuredModel.newest.name])
        let table = model.thresholds
        XCTAssertEqual(
            [GrammarGuard.ChangeClass.unknownToKnown, .otherWord, .meaningTurner, .wordForm, .wordAdded, .wordRemoved, .joined, .split, .apostrophe, .capital].map { table[$0] },
            [0.35, 0.85, 0.9, 0.9, 0.95, 0.95, 0.8, 0.85, 0.5, 0.95]
        )
        XCTAssertEqual([table[.unknownToKnown, .edgeSlip], table[.unknownToKnown, .twoSlips], table[.unknownToKnown, .listed], table[.otherWord, .twoSlips]], [0.95, 0.98, 0.75, 0.99])
        XCTAssertEqual([table.alone, table.forAText(ofWords: 4)[.meaningTurner, .mixedUp]], [0.45, 0.6])
        XCTAssertEqual(model.sureFixes.limits[.unknownToKnown], .init(2, 0.9979, 0.997, beforeReturn: 0.9979))
        XCTAssertEqual(model.sureFixes.limits[.meaningTurner], .init(2, 0.9965, 0.995, beforeReturn: 0.9965))
        XCTAssertEqual(model.sureFixes.slippedSpace, .init(2, 0.85, 0.85, beforeReturn: 0.8725))
        XCTAssertEqual([model.wordAsking.sureMargin, model.wordAsking.likelyMargin], [5, 2.5])
        XCTAssertEqual(model.wordAsking.secondLook, SecondLook.Limits(none: 0.6, some: 0.8, much: 0.98, split: 0.7, firstWord: 0.98, firstWordIsTwo: 0.95))
    }

    /// Nothing is asked before it is ready, and it is asked about single words in the way it was measured with.
    ///
    /// Fails without: each of the conditions in `wordJudgeEndpoint`.
    func testItIsAskedAboutWordsOnlyWhileItRuns() {
        func endpoint(_ serving: Bool, _ key: String, _ model: MeasuredModel?) -> LlamaNextWordScorer.Endpoint? {
            LlamaServerManager.wordJudgeEndpoint(isServing: serving, port: 1, apiKey: key, model: model)
        }
        XCTAssertEqual(endpoint(true, "k", .newest)?.asking, MeasuredModel.newest.wordAsking)
        XCTAssertNil(endpoint(false, "k", .newest))
        XCTAssertNil(endpoint(true, "", .newest))
        XCTAssertNil(endpoint(true, "k", nil))
    }
}
