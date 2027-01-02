import XCTest
@testable import WriteRightCore

/// The measured figures of the model, as the papers say them. With another file of it the new ones are written here, and
/// the tests say in which paper the old ones still stand. (Its size comes from `MeasuredModel.marks`, and the time of a line from
/// README.md, see `RepositoryFiles.timeForALine`.)
enum PaperFigures {
    static let wrongLines = 1_644, rightLines = 1_787
    // WITH ANOTHER FILE: its figures. The tests name the papers that still have the old ones. By hand, in README.md and CHANGELOG.md: which
    // kinds of mistakes it finds and misses, how many of the changed right lines do harm, and its memory in the column "Memory".
    /// Of the 1,644 lines with mistakes, those in which every mistake is put right, and of the 1,787 right lines, those that are changed.
    static let repaired = 996, changed = 24
    /// Of the 905 lines that had no part in any decision.
    static let repairedOfTheLastExam = 539
    /// What its process takes while somebody writes, the file included.
    static let memory = "510 MB"
}

final class PaperFiguresTests: XCTestCase {
    /// Fails without: each of the figures in each of the papers.
    func testThePapersSayWhatWasMeasured() throws {
        typealias Now = PaperFigures
        let file = MeasuredModel.newest.filename, download = try XCTUnwrap(ModelDownloader.model), time = try RepositoryFiles.timeForALine()
        let size = "\(download.approxSizeMB) MB"
        func share(_ part: Int, _ whole: Int, _ digits: Int) -> String { String(format: "%.\(digits)f %%", 100 * Double(part) / Double(whole)) }
        XCTAssertNotNil(Int(time), time)
        for (paper, sentences) in [
            ("README.md", [
                "| \(Now.repaired) (\(share(Now.repaired, Now.wrongLines, 0))) |", "| \(Now.changed) (\(share(Now.changed, Now.rightLines, 1))) |",
                "of the \(Now.changed) changed right lines", "it takes about \(Now.memory) of memory", "**\(MeasuredModel.newest.name)** (about \(time) ms for a line",
                "**\(MeasuredModel.newest.name)** (\(size))", "downloads the same model once (\(size),",
            ]),
            ("MODEL.md", [
                "`\(file)` (\(size))", "puts every mistake right in \(Now.repaired).", "it changes \(Now.changed).", "it is \(Now.repairedOfTheLastExam) of 905.",
                "about \(Now.memory) of memory",
            ]),
            ("NOTICE", ["WriteRight.dmg bundles `\(file)`.", "from the release `\(MeasuredModel.newest.release)`"]),
        ] {
            let text = try RepositoryFiles.text(of: paper)
            for sentence in sentences { XCTAssertTrue(text.contains(sentence), "\(paper) has to say: \(sentence)") }
        }
    }

    /// Fails without: one of the sizes that are free again, as they are in `MeasuredModel.earlierFiles`.
    func testTheChangelogSaysWhatIsDeleted() throws {
        let section = try XCTUnwrap(RepositoryFiles.part(of: RepositoryFiles.text(of: "CHANGELOG.md"), from: "\n## 1.3.10\n", to: "\n## 1.3.9\n"))
        for file in MeasuredModel.earlierFiles {
            let size = Int((Double(file.bytes) / 1_048_576).rounded()).formatted(.number.locale(Locale(identifier: "en_US")))
            XCTAssertTrue(section.contains("\(size) MB"), "\(file.name): \(size) MB")
        }
    }
}
