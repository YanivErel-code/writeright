import Foundation

/// What becomes of the larger model (Gemma 3 1B, 769 MB), now that the one inside the full app is a
/// new one (`MeasuredModel.reader`).
public enum LargerModelPlan: CaseIterable, Sendable {
    /// As up to 1.3.6: a Lite copy downloads the larger one, and the full app offers it in Settings.
    case offered
    /// The new one takes its place: a Lite copy downloads that, the full app offers nothing, and
    /// somebody who uses one of the earlier models is told in Settings that there is a better one.
    case replaced

    /// The one place where this is decided.
    public static let current: LargerModelPlan = .replaced

    /// The model a copy without one (Lite) downloads. The larger one as long as the new one has no
    /// numbers: a file that cannot be checked is never downloaded.
    public var liteModel: DownloadableModelSpec { liteModel(newest: ModelDownloader.readerModel) }

    func liteModel(newest: DownloadableModelSpec?) -> DownloadableModelSpec {
        switch self {
        case .offered: return ModelDownloader.largerModel
        case .replaced: return newest ?? ModelDownloader.largerModel
        }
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
    ///   - chosen: the model in use.
    ///   - available: the models on this Mac, the one inside the app among them.
    public func row(chosen: String, available: [String]) -> Row? {
        row(chosen: chosen, available: available, newest: ModelDownloader.readerModel)
    }

    func row(chosen: String, available: [String], newest: DownloadableModelSpec?) -> Row? {
        func first(_ model: MeasuredModel) -> String? { available.first { model.isNamed(in: $0) } }
        switch self {
        case .offered:
            guard first(.larger) == nil else { return nil }
            let larger = ModelDownloader.largerModel
            // Compared only with the model that comes with the full app: a Lite copy starts with
            // none, and an older one has Google's own of the same size.
            guard first(.reader) != nil || first(.small) != nil else {
                return Row(title: "Model trained for WriteRight", text: larger.source, action: .download(larger))
            }
            return Row(
                title: "Larger model",
                text: "Finds more mistakes, and takes longer for each check. " + larger.source,
                action: .download(larger)
            )
        case .replaced:
            let usesAnEarlierOne = MeasuredModel.larger.isNamed(in: chosen) || MeasuredModel.small.isNamed(in: chosen)
            if let here = first(.reader) {
                // Somebody who chose a model of their own is left alone: the list has both
                guard usesAnEarlierOne else { return nil }
                return Row(
                    title: "Newer model",
                    text: "The model that comes with WriteRight is now better and faster than this one.",
                    action: .use(path: here)
                )
            }
            guard let newest else { return nil }
            return Row(
                title: usesAnEarlierOne ? "Newer model" : "Model trained for WriteRight",
                text: (usesAnEarlierOne ? "WriteRight's new model is better and faster than this one. " : "") + newest.source,
                action: .download(newest)
            )
        }
    }
}
