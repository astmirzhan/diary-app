import CryptoKit
import Foundation

/// Errors an extractor reports instead of returning a wrong empty result.
public enum ExtractionError: Error, Equatable {
    /// The model answered, but not with readable JSON (prose, truncated output).
    case unreadableOutput
}

/// How the extraction prompt reaches the model, and the cache version derived from it.
public enum ExtractionPrompt {
    /// The prompt and the note as one user turn. Gemma has no system role, and this is the
    /// form the benchmark measured.
    public static func userTurn(prompt: String, note: String) -> String {
        prompt + "\n\nNote:\n" + note
    }

    /// `"<model>/<sha256 prefix of the prompts>"`: changing the model or any prompt
    /// invalidates cached extractions.
    public static func version(model: String, prompts: [String]) -> String {
        var data = Data()
        for prompt in prompts {
            let bytes = Data(prompt.utf8)
            withUnsafeBytes(of: UInt64(bytes.count).bigEndian) { data.append(contentsOf: $0) }
            data.append(bytes)
        }
        let digest = SHA256.hash(data: data).map { String(format: "%02x", $0) }.joined()
        return "\(model)/\(digest.prefix(12))"
    }
}
