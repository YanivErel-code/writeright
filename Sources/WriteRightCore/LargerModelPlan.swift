import Foundation

/// What becomes of the larger one of the two models WriteRight has now: the 0.6B (`MeasuredModel.compactReader`) and the 1.7B
/// (`MeasuredModel.largeReader`), which finds more, takes longer for each check and needs more than twice the memory. One of them
/// comes inside the full app, and the other one is offered in Settings.
///
/// Version 1.3.7 had the 1.7B inside. What it finds more was not worth a gigabyte of memory all day, and since 1.3.8 it is for those
/// who ask for it.
///
/// Everything else follows from `current`: what a Lite copy downloads, the rows in Settings, which model goes first where
/// several are on a Mac, the file that is packed and the ones a release has to hold (`scripts/enter_model.sh` reads the line
/// below for `package_dmg.sh` and `publish_release.sh`).
public enum LargerModelPlan: CaseIterable, Sendable {
    /// The 0.6B comes inside the app, and the 1.7B is offered.
    case offered
    /// The 1.7B comes inside the app, and the 0.6B is offered.
    case inside

    /// The one place where this is decided.
    public static let current: LargerModelPlan = .offered

    /// The model inside the full app. A Lite copy downloads the same one.
    var modelInside: MeasuredModel { self == .offered ? .compactReader : .largeReader }

    /// The models trained for WriteRight, the best one for most people first.
    var order: [MeasuredModel] {
        (self == .offered ? [.compactReader, .reader, .largeReader] : [.largeReader, .compactReader, .reader]) + [.small, .larger]
    }

    /// The model a copy without one (Lite) downloads. The larger one of the earlier models as long as the one it should be has
    /// no numbers: a file that cannot be checked is never downloaded.
    public var liteModel: DownloadableModelSpec { liteModel(spec: ModelDownloader.readerModel) }

    /// `spec`: the numbers of a model, or nil for one that cannot be downloaded yet.
    func liteModel(spec: (MeasuredModel) -> DownloadableModelSpec?) -> DownloadableModelSpec {
        spec(modelInside) ?? ModelDownloader.largerModel
    }

    /// The row about another model under Settings -> Language Model.
    public struct Row: Equatable, Sendable {
        public enum Action: Equatable, Sendable {
            case download(DownloadableModelSpec)
            /// The file is on this Mac already: inside the app, or downloaded earlier.
            case use(path: String)
        }

        public let title: String
        public let text: String
        public let action: Action

        public var buttonTitle: String {
            if case .use = action { return "Use It" }
            return "Download"
        }

        /// What the button does. Another path in the settings is all it takes: the list of the models above it
        /// loads the one they name.
        public func take(settings: AppSettings, download: (DownloadableModelSpec) -> Void) {
            switch action {
            case .download(let spec): download(spec)
            case .use(let path): settings.modelPath = path
            }
        }
    }

    /// Nil when there is nothing to offer.
    /// - Parameters:
    ///   - chosen: the model the settings name. Before its first download a Lite copy names the file it would get.
    ///   - available: the models on this Mac, the one inside the app among them.
    public func row(chosen: String, available: [String]) -> Row? {
        row(chosen: chosen, available: available, spec: ModelDownloader.readerModel)
    }

    func row(chosen: String, available: [String], spec: (MeasuredModel) -> DownloadableModelSpec?) -> Row? {
        func onThisMac(_ model: MeasuredModel) -> String? { available.first { model.isNamed(in: $0) } }
        // A name without its file is no model that somebody uses
        let used = available.contains(chosen) ? MeasuredModel.named(in: chosen) : nil

        // Whoever uses one of the two is offered the other one until it is on this Mac. Then the list above has both
        if let used, used == .compactReader || used == .largeReader {
            let other: MeasuredModel = used == .compactReader ? .largeReader : .compactReader
            guard onThisMac(other) == nil, let download = spec(other) else { return nil }
            let memory = "about \(other.memory) of memory instead of \(used.memory)"
            let text = other == .largeReader
                ? "Finds more mistakes, uses \(memory), and takes longer for each check. "
                : "Uses \(memory), is faster, and finds fewer mistakes. "
            return Row(title: other == .largeReader ? "Larger model" : "Smaller model", text: text + download.source, action: .download(download))
        }
        // The small model of 1.3.7: whoever has it is told of the one that took its place, whichever comes inside
        if used == .reader {
            let text = "The same model made smaller: it finds as much, and uses less memory."
            if let newer = onThisMac(.compactReader) { return Row(title: "Newer model", text: text, action: .use(path: newer)) }
            return spec(.compactReader).map { Row(title: "Newer model", text: text + " " + $0.source, action: .download($0)) }
        }

        // Somebody who chose a model of their own is left alone: the list has all of them
        if used == nil, MeasuredModel.allCases.contains(where: { $0.isReader && onThisMac($0) != nil }) { return nil }
        // The larger one is not faster than every earlier model
        let isHow = self == .offered ? "better and faster" : "better"
        if let inside = onThisMac(modelInside) {
            return Row(title: "Newer model", text: "The model that comes with WriteRight is now \(isHow) than this one.", action: .use(path: inside))
        }
        guard let newest = spec(modelInside) else { return nil }
        return Row(
            title: used == nil ? "Model trained for WriteRight" : "Newer model",
            text: (used == nil ? "" : "WriteRight's new model is \(isHow) than this one. ") + newest.source,
            action: .download(newest)
        )
    }
}
