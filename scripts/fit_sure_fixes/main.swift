import AppKit
import Foundation

// Types lines as somebody would and writes down, for every moment at which the app asks, what the check of the sentence would change and how sure the model was.
// Nothing of it goes in. Compiled together with Sources/WriteRightCore by fit.sh.
//
//   log <port> <file with the server's key> <compact|large> <lines.jsonl> <log.jsonl>
//
// A line of the input: {"id": ..., "input": the line as it was typed, "output": the line put right}. A run that was stopped goes on where it was.
let arguments = CommandLine.arguments
let port = Int(arguments[1])!, key = try! String(contentsOfFile: arguments[2], encoding: .utf8).trimmingCharacters(in: .whitespacesAndNewlines)
let model: MeasuredModel = arguments[3] == "large" ? .largeReader : .compactReader, engine = GrammarProofreader.Engine.measuredModel(model)
let scorer = LlamaNextWordScorer(endpoint: { LlamaNextWordScorer.Endpoint(port: port, apiKey: key, asking: model.wordAsking!) })
let fixer = FastTypoCorrector(), second = SecondLook(reader: scorer, pauseAfterFailure: 0), reader = GivableReply(timeoutSeconds: 60)
fixer.wordJudge = ModelWordJudge(scorer: scorer, timeLimit: 5, pauseAfterFailure: 0)
let personal = AppSettings.defaultPersonalDictionary

func object(_ line: Data) -> [String: Any]? { (try? JSONSerialization.jsonObject(with: line)) as? [String: Any] }

func pieces(of text: String) async -> [[String: Any]] {
    let result = try? await GrammarProofreader.suggestion(for: text, engine: engine, personalDictionary: personal, typoFixer: { $0 }, ask: { sent, examples in
        try await reader.reply(to: sent, port: port, apiKey: key, includeFewShot: examples, plainly: true)
    })
    guard let result = result ?? nil else { return [] }
    return SentencePiece.pieces(of: result).map { piece in
        [
            "place": piece.place.lowerBound, "end": piece.place.upperBound, "typed": piece.typed, "meant": piece.meant, "behind": piece.wordsBehind,
            "slipped": piece.isASlippedSpace,
            "turns": !(piece.isASlippedSpace && piece.hasTheSameLetters) && piece.changes.contains(where: SureFixes.turnsTheMeaning)
                || !piece.isASlippedSpace && piece.changes.contains { SureFixes.addsOrRemovesAWord($0) || SureFixes.mayTakeAName($0) },
            "changes": piece.changes.filter { $0.changeClass != .capital }.map { ["kind": $0.changeClass!.rawValue, "sure": $0.confidence ?? 0] as [String: Any] },
        ]
    }
}

var done: Set<String> = [], kept = Data()
for line in (FileManager.default.contents(atPath: arguments[5]) ?? Data()).split(separator: 10) {
    guard let row = object(Data(line)) else { continue }
    done.insert("\(row["id"]!)")
    kept += line + [10]
}
FileManager.default.createFile(atPath: arguments[5], contents: kept)
let out = FileHandle(forWritingAtPath: arguments[5])!
out.seekToEndOfFile()

for line in FileManager.default.contents(atPath: arguments[4])!.split(separator: 10) {
    guard var row = object(Data(line)), !done.contains("\(row["id"]!)") else { continue }
    let text = (row["input"] as! String).split(separator: "\n").joined(separator: " ")
    var typed = "", last = "", moments: [[String: Any]] = []
    fixer.resetCapsLockStreak()
    for key in text + "\n" {
        let atReturn = key == "\n", endsAWord = key.isWhitespace || ".,!?;:)".contains(key)
        if endsAWord, let end = typed.last, !end.isWhitespace {
            // The instant fixer, and where it has nothing the second look
            if let span = atReturn ? fixer.fixBeforeReturn(in: typed, personalDictionary: personal)
                : fixer.correctTrailingSpan(in: typed, allowFieldStartCapitalization: false, personalDictionary: personal)
            {
                typed = String(typed.dropLast(span.oldLength)) + span.replacement
            } else {
                for word in fixer.wordsLeft(in: typed, personalDictionary: personal) {
                    guard let meant = second.meant(by: word, before: .now() + 5, isKnown: fixer.isAWordPeopleUse) else { continue }
                    let fix = LiveFix(word: word.typed, meant: meant, behind: word.behind)
                    guard fix.back <= SecondLook.furthestBack, !atReturn || WordBeforeReturn.mayBeFixed(in: typed) else { continue }
                    typed = String(typed.dropLast(fix.original.count)) + fix.replacement
                    break
                }
            }
        }
        let now = (atReturn ? typed : typed + String(key)).trimmingCharacters(in: .whitespaces)
        if atReturn || endsAWord && key != ")" && now != last, let asked = WordDiff.extractActiveSentence(from: now, caretUTF16Location: nil),
           SentenceByItself.isASentence(asked.sentence)
        {
            last = now
            let found = await pieces(of: asked.sentence)
            if !found.isEmpty {
                let start = (now as NSString).substring(to: asked.range.location).count
                moments.append(["atReturn": atReturn, "start": start, "length": asked.sentence.count, "pieces": found])
            }
        }
        if !atReturn { typed.append(key) }
    }
    row["typed"] = typed
    row["moments"] = moments
    out.write(try! JSONSerialization.data(withJSONObject: row, options: [.sortedKeys, .withoutEscapingSlashes]) + Data("\n".utf8))
}
