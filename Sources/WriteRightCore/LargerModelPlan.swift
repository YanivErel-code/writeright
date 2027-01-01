import Foundation

/// What becomes of the larger one of the two models WriteRight has now: the 0.6B (`MeasuredModel.reader`) and the 1.7B
/// (`MeasuredModel.largeReader`), which finds more and takes longer for each check. One of them comes inside the full app, and
/// the other one is offered in Settings.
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
    var modelInside: MeasuredModel { self == .offered ? .reader : .largeReader }

    /// The models trained for WriteRight, the best one for most people first.
    var order: [MeasuredModel] { (self == .offered ? [.reader, .largeReader] : [.largeReader, .reader]) + [.small, .larger] }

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
        if let used, used.isReader {
            let other: MeasuredModel = used == .reader ? .largeReader : .reader
            guard onThisMac(other) == nil, let download = spec(other) else { return nil }
            let text = other == .largeReader
                ? "Finds more mistakes, and takes longer for each check. "
                : "Faster on an older Mac, and finds fewer mistakes. "
            return Row(title: other == .largeReader ? "Larger model" : "Smaller model", text: text + download.source, action: .download(download))
        }

        // Somebody who chose a model of their own is left alone: the list has all of them
        if used == nil, onThisMac(.reader) ?? onThisMac(.largeReader) != nil { return nil }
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
