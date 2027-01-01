import XCTest
@testable import WriteRightCore

/// The measured figures of the two models of now, as the papers say them. With another file of a model its new ones are written here, and
/// the tests say in which paper the old ones still stand. (Sizes come from `MeasuredModel.marks`, the memory from `MeasuredModel.memory`, and
/// the time of a line from README.md, see `RepositoryFiles.timeForALine`.)
struct PaperFigures {
    /// Of the 1,644 lines with mistakes, those in which every mistake is put right, and of the 1,787 right lines, those that are changed.
    let repaired: Int, changed: Int
    /// Of the 905 lines that had no part in any decision.
    let repairedOfTheLastExam: Int

    static let wrongLines = 1_644, rightLines = 1_787
    // WITH ANOTHER FILE: its figures. The tests name the papers that still have the old ones. By hand, in README.md and CHANGELOG.md: which
    // kinds of mistakes it finds and misses, how many of the changed right lines do harm, and its memory in the column "Memory".
    static let of: [MeasuredModel: PaperFigures] = [
        .compactReader: PaperFigures(repaired: 916, changed: 29, repairedOfTheLastExam: 496),
        .largeReader: PaperFigures(repaired: 1_044, changed: 22, repairedOfTheLastExam: 565),
    ]

    static func written(_ number: Int) -> String { number.formatted(.number.locale(Locale(identifier: "en_US"))) }
}

final class PaperFiguresTests: XCTestCase {
    /// Fails without: each of the figures in each of the papers, for both models.
    func testThePapersSayWhatWasMeasured() throws {
        let inside = LargerModelPlan.current.modelInside, other: MeasuredModel = inside == .largeReader ? .compactReader : .largeReader
        let first = try XCTUnwrap(PaperFigures.of[inside]), second = try XCTUnwrap(PaperFigures.of[other]), number = PaperFigures.written
        func share(_ part: Int, _ whole: Int, _ digits: Int) -> String { String(format: "%.\(digits)f %%", 100 * Double(part) / Double(whole)) }
        func repaired(_ figures: PaperFigures) -> String { "\(number(figures.repaired)) (\(share(figures.repaired, PaperFigures.wrongLines, 0)))" }
        func changed(_ figures: PaperFigures) -> String { "\(figures.changed) (\(share(figures.changed, PaperFigures.rightLines, 1)))" }
        let size = { (model: MeasuredModel) in model == .largeReader ? "1.7B" : "0.6B" }
        for (paper, sentences) in [
            ("README.md", [
                "| \(repaired(first)) | \(repaired(second)) |", "| \(changed(first)) | \(changed(second)) |", "of the \(first.changed) changed right lines",
                "it takes about \(inside.memory) of memory with the \(size(inside)) and \(other.memory) with the \(size(other))",
            ]),
            ("MODEL.md", [
                "puts every mistake right in \(number(first.repaired)) with the \(size(inside)) and in \(number(second.repaired)) with the \(size(other))",
                "it changes \(first.changed) and \(second.changed) ",
                "it is \(first.repairedOfTheLastExam) of 905 with the \(size(inside)) and \(second.repairedOfTheLastExam) with the \(size(other))",
                "about \(other.memory) and not \(inside.memory)",
            ]),
        ] {
            let text = try RepositoryFiles.text(of: paper)
            for sentence in sentences { XCTAssertTrue(text.contains(sentence), "\(paper) has to say: \(sentence)") }
        }
    }

    /// What is new in the version that brought this model inside. (Later versions have sections of their own, and this one stays as it is.)
    func testTheChangelogSaysTheSame() throws {
        let changelog = try RepositoryFiles.text(of: "CHANGELOG.md")
        let section = try XCTUnwrap(RepositoryFiles.part(of: changelog, from: "\n## 1.3.8\n", to: "\n## 1.3.7\n"))
        let small = try XCTUnwrap(PaperFigures.of[.compactReader]), download = try XCTUnwrap(ModelDownloader.readerModel(.compactReader))
        for sentence in [
            "it puts every mistake right in \(PaperFigures.written(small.repaired)) ", "it changes \(small.changed) ", "a file of \(download.approxSizeMB) MB",
            "about \(MeasuredModel.compactReader.memory) of memory", "about \(try RepositoryFiles.timeForALine(.compactReader)) ms",
        ] { XCTAssertTrue(section.contains(sentence), "CHANGELOG.md has to say: \(sentence)") }
    }
}
