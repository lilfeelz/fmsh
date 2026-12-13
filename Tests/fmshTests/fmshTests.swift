import Foundation
import Testing

@testable import fmsh

@Suite("fmsh Tests")
struct FmshTests {
  @Test("ANSI escape sequences are stripped")
  func ansiStripping() {
    #expect(stripANSI("\u{1B}[31merror\u{1B}[0m: \u{1B}[1;32mok\u{1B}[m") == "error: ok")
    #expect(stripANSI("plain text") == "plain text")
  }

  @Test("CLI argument parsing handles -p, multiple -c flags, and remaining words")
  func argumentParsing() throws {
    let files: [String: String] = [
      "a.md": "\u{1B}[32mfirst note\u{1B}[0m",
      "b.md": "second note",
    ]
    let parsed = try parseArguments(
      ["-p", "git ", "-c", "a.md", "-c", "b.md", "list", "branches"],
      readFile: { path in
        guard let text = files[path] else {
          throw NSError(domain: NSCocoaErrorDomain, code: 260)
        }
        return text
      }
    )
    #expect(parsed.prefix == "git ")
    #expect(parsed.notes == "first note\nsecond note\n")
    #expect(parsed.remaining == ["list", "branches"])
  }

  @Test("CLI argument parsing throws when -c file cannot be read")
  func argumentParsingMissingFile() {
    let error = NSError(domain: NSCocoaErrorDomain, code: 260)
    #expect(
      throws: ArgumentError.fileReadFailed(path: "missing.md", message: error.localizedDescription)
    ) {
      _ = try parseArguments(
        ["-c", "missing.md", "query"],
        readFile: { _ in throw error }
      )
    }
  }

  @Test("CLI argument parsing returns empty fields for empty input")
  func argumentParsingEmptyInput() throws {
    let parsed = try parseArguments([])
    #expect(parsed == ParsedArguments(prefix: "", notes: "", remaining: []))
  }

  @Test(
    "CLI argument parsing leaves a flag without a value in the request", arguments: ["-p", "-c"])
  func argumentParsingTrailingFlag(flag: String) throws {
    let parsed = try parseArguments(["-p", "git ", flag]) { path in
      Issue.record("Unexpected file read for \(path)")
      return ""
    }
    #expect(parsed == ParsedArguments(prefix: "git ", notes: "", remaining: [flag]))
  }

  @Test("CLI argument parsing stops at the first unrecognized token", arguments: ["list", "--"])
  func argumentParsingStopsAtRequest(firstWord: String) throws {
    let request = [firstWord, "-p", "literal prefix", "-c", "literal path"]
    let parsed = try parseArguments(["-p", "git "] + request) { path in
      Issue.record("Unexpected file read for \(path)")
      return ""
    }
    #expect(parsed == ParsedArguments(prefix: "git ", notes: "", remaining: request))
  }

  @Test("CLI argument parsing uses the last prefix, including an empty value")
  func argumentParsingRepeatedPrefix() throws {
    let parsed = try parseArguments(["-p", "git ", "-p", ""])
    #expect(parsed == ParsedArguments(prefix: "", notes: "", remaining: []))
  }

  @Test("Instruction rendering substitutes {{shell}} and appends non-empty prefix")
  func instructionRendering() {
    let tpl = "Shell is {{shell}}."
    #expect(
      renderInstructions(template: tpl, shell: "zsh", prefix: "")
        == "Shell is zsh."
    )
    #expect(
      renderInstructions(template: tpl, shell: "fish", prefix: "   ")
        == "Shell is fish."
    )
    #expect(
      renderInstructions(template: tpl, shell: "bash", prefix: "git commit ")
        == "Shell is bash.\nEvery command starts with: git commit"
    )
    #expect(resolveShell("/bin/zsh") == "zsh")
    #expect(resolveShell(nil) == "zsh")
  }

  @Test("Shell resolution falls back when the path has no components", arguments: ["", "/", "///"])
  func shellResolutionEmptyPath(path: String) {
    #expect(resolveShell(path) == "zsh")
  }

  @Test("Prompt is the question when notes are empty")
  func promptWithoutNotes() {
    #expect(buildPrompt(question: "list branches", notes: "") == "list branches")
  }

  @Test("Prompt includes reference notes before the request")
  func promptWithNotes() {
    let prompt = buildPrompt(question: "list branches", notes: "use git\ninclude remote branches")
    #expect(prompt == "Reference notes:\nuse git\ninclude remote branches\nRequest: list branches")
  }

  @Test("Prompt keeps at most 8,000 note characters and preserves the request")
  func promptTruncatesNotes() {
    let notes = String(repeating: "e\u{301}", count: 8_000)
    let prompt = buildPrompt(question: "list branches", notes: notes + "discard this")
    #expect(prompt == "Reference notes:\n\(notes)\nRequest: list branches")
  }

  @Test("Candidate normalization enforces prefix, filters newlines, and deduplicates")
  func candidateNormalization() {
    let raw = [
      "  status -s  ",
      "git status -s",
      "log --oneline\nrm -rf /",
      "   ",
      "diff --staged",
    ]
    let normalized = normalizeCandidates(raw, prefix: "git ")
    #expect(normalized == ["git status -s", "git diff --staged"])

    let noPrefix = normalizeCandidates([" ls -la ", "ls -la", "pwd\nwhoami"], prefix: "  ")
    #expect(noPrefix == ["ls -la"])
  }

  @Test("Candidate normalization trims outer line breaks and rejects embedded ones")
  func candidateNormalizationLineBreaks() {
    let raw = ["\r\nstatus\r\n", "status\rlog", "status\u{2028}log"]
    #expect(normalizeCandidates(raw, prefix: "git ") == ["git status"])
  }
}
