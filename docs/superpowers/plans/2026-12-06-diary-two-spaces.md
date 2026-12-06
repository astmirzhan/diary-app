# diary: two spaces, auto-linked graph — Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.
>
> **Agent team mode:** this plan is built for a Claude Code agent team. Phase 0 is done by the lead alone. Phase 1 has four tracks (Storage, Interface, Graph, Model) that run in parallel, each teammate in its own git worktree, touching only the files its track owns. Phase 2 is done by the lead after all tracks are merged.

**Goal:** A native macOS app with two separate spaces (Personal diary, Knowledge notes) where free text is turned into entities by an on-device model and shown as an Obsidian-like graph.

**Architecture:** `DiaryCore` (pure Swift, tested) holds notes, storage, decisions, linking, tracker math and graph layout. `DiaryApp` (SwiftUI) is a thin layer. Entity extraction sits behind the `EntityExtractor` protocol: a `StubExtractor` is used until the model spike picks a model, then `MLXExtractor` replaces it with no other code changes.

**Tech Stack:** Swift 5.9, SwiftUI, Swift Charts, XCTest, SwiftPM, CryptoKit, Carbon hotkey API; MLX (Python `mlx-lm` for the spike, `mlx-swift` for the app).

**Spec:** `docs/superpowers/specs/2026-12-06-diary-two-spaces-design.md` (read §2, §4, §7, §8a before starting any task).

## Global Constraints

- macOS 14+, Swift 5.9, SwiftPM package `diary-app` (no Xcode project).
- All data and AI stay on the device; storage root = iCloud Documents `DiaryApp/`, fallback `~/Library/Application Support/DiaryApp/`.
- Spaces are fully separate: no entity, note, decision or index is shared between `Personal/` and `Knowledge/`.
- Notes stay plain Markdown with front matter; unknown front matter keys must survive a load/save round trip.
- Silent link only on exact name/alias match or for a brand-new entity; several candidates → suggestion. Never a blocking dialog.
- No code copied from Obsidian (closed source). MIT licence.
- Model weights are never committed (`spike/model-bench/models/` and any `*.safetensors` in `.gitignore`).
- Any new dependency, `pip install` or model download: ask the lead, who asks the owner, before doing it.
- Commits as `astmirzhan <mysyrgalievm@gmail.com>`; no Claude / Anthropic mention in commits, PRs or files.
- Code, names, comments, commits in English. UI copy short: labels, placeholders, buttons, short errors only.
- Teammates do not read or write Claude Memory; report to the lead via messages and the task list.

## Review Focus

1. **Russian word forms** ("Мексика", "в Мексике") must hit the same entity once an alias is known — Task 2 test `testAliasMatchIsCaseAndFormInsensitive`.
2. **Editing a note** must drop mentions that are no longer in the text — Task 2 test `testReapplyDropsStaleMentions`.
3. **A rejected or undone link** must not come back on re-extraction — Task 2 test `testRejectedNameIsNeverRelinked`.
4. **Notes edited outside the app** (Obsidian, Finder) with extra front matter keys or missing `weight`/`mood` must load without loss — Task 1 test `testDecodeKeepsUnknownKeys`.
5. **Midnight / reopening "Today"** must return the same day file for the same date, not a duplicate — Task 1 test `testDayReturnsSameNoteForSameDate`.

---

## Phase 0 — Lead, sequential

### Task 0: Shared contracts and worktrees

**Files:**
- Create: `Sources/DiaryCore/Contracts/Space.swift`, `Sources/DiaryCore/Contracts/Note.swift`, `Sources/DiaryCore/Contracts/NoteRepository.swift`, `Sources/DiaryCore/Contracts/EntityExtractor.swift`
- Modify: `Sources/DiaryCore/GraphModels.swift` (extend `EntityKind`, add `Mention`, add `mentions` to `DiaryGraph`)
- Modify: `.gitignore`
- Test: `Tests/DiaryCoreTests/ContractsTests.swift`

**Interfaces (Produces — every track codes against these, do not rename):**
```swift
public enum Space: String, CaseIterable, Codable, Sendable { case personal, knowledge }
extension Space { public var folderName: String }            // "Personal" / "Knowledge"

public enum NoteKind: String, Codable, Sendable { case day, note }
public struct Note: Identifiable, Equatable, Codable, Sendable {
    public let id: UUID
    public let space: Space
    public var kind: NoteKind
    public var created: Date
    public var day: String?          // "YYYY-MM-DD", day notes only
    public var body: String
    public var weight: Double?       // kg, Personal day notes only
    public var mood: Int?            // 1...10, Personal day notes only
    public var extraFrontMatter: [String: String]
}

public protocol NoteRepository: AnyObject {
    func all(in space: Space) throws -> [Note]               // newest first
    func day(_ date: String) throws -> Note                  // Personal; returns existing or a new unsaved note
    func save(_ note: Note) throws
    func delete(_ note: Note) throws
}
public final class InMemoryNoteRepository: NoteRepository     // for UI previews and tests

public enum EntityKind: String, Codable, Sendable {
    case person, project, topic, emotion, place, organisation, concept, resource, event, subject
}
public struct ExtractedEntity: Equatable, Codable, Sendable {
    public var name: String          // canonical form, e.g. "Мексика"
    public var surface: String       // as written, e.g. "в Мексике"
    public var kind: EntityKind
    public var paragraph: Int        // 0-based paragraph index in the note body
}
public protocol EntityExtractor: Sendable {
    func extract(from text: String, space: Space) async throws -> [ExtractedEntity]
}
public struct StubExtractor: EntityExtractor   // capitalised words → .person (Personal) / .concept (Knowledge)

public struct Mention: Codable, Equatable, Sendable {
    public let entityID: UUID
    public let noteID: UUID
    public let paragraph: Int
}
// DiaryGraph gains: public var mentions: [Mention]  (decoded with default [] for old graph.json)
```

- [ ] **Step 1:** Write `ContractsTests`: `testStubExtractorFindsCapitalisedWords` (Personal, "Сегодня с Бекой доделали K7" → names contain "Бекой", "K7"; kind `.person`) and `testOldGraphJSONDecodesWithEmptyMentions` (JSON without `mentions` decodes, `mentions.isEmpty`).
- [ ] **Step 2:** Run `swift test --filter ContractsTests` → FAIL (types missing).
- [ ] **Step 3:** Add the types above. `StubExtractor` skips the first word of each sentence. `InMemoryNoteRepository.day(_:)` returns the stored day note for that date or a new one.
- [ ] **Step 4:** Run `swift test` → all PASS (old tests still green).
- [ ] **Step 5:** Add `spike/model-bench/models/`, `spike/model-bench/.venv/`, `*.safetensors` to `.gitignore`. Commit `feat(core): add shared contracts for spaces, notes and extraction`.
- [ ] **Step 6:** Create one worktree per track from this commit:
  ```bash
  git worktree add ../diary-storage -b track/storage
  git worktree add ../diary-ui      -b track/ui
  git worktree add ../diary-graph   -b track/graph
  git worktree add ../diary-model   -b track/model
  ```
  Then spawn the four teammates, each told its worktree path and its task numbers.

---

## Phase 1 — Parallel tracks

File ownership is strict: a teammate edits only files listed in its own tasks. A change needed in a contract file → message the lead.

### Track Storage (teammate "storage", worktree `../diary-storage`)

#### Task 1: Space paths, Markdown codec, file repository, migration

**Files:**
- Create: `Sources/DiaryCore/Storage/SpacePaths.swift`, `Sources/DiaryCore/Storage/NoteMarkdown.swift`, `Sources/DiaryCore/Storage/FileNoteRepository.swift`, `Sources/DiaryCore/Storage/LegacyMigration.swift`
- Test: `Tests/DiaryCoreTests/StorageTests.swift`

**Interfaces:**
- Consumes: `Space`, `Note`, `NoteRepository` (Task 0); legacy `DiaryEntry.parse` and `EntryStore` layout.
- Produces:
  ```swift
  public struct SpacePaths: Sendable {
      public init(root: URL)
      public static func defaultRoot() -> URL               // iCloud Documents/DiaryApp, else App Support/DiaryApp
      public func directory(for: Space) -> URL               // root/Personal, root/Knowledge
      public func notesDirectory(for: Space) -> URL          // .../days for Personal, .../notes for Knowledge
      public func indexDirectory(for: Space) -> URL          // .../.index
      public func decisionsURL(for: Space) -> URL            // .../decisions.json
      public func graphURL(for: Space) -> URL                // .../.index/graph.json
  }
  public enum NoteMarkdown {
      public static func encode(_ note: Note) -> String
      public static func decode(_ text: String, space: Space, kind: NoteKind) -> Note?
  }
  public final class FileNoteRepository: NoteRepository { public init(paths: SpacePaths) }
  public enum LegacyMigration { public static func migrate(legacyEntries: URL, into paths: SpacePaths) throws -> Int }
  ```
- File names: Personal `days/YYYY-MM-DD.md`; Knowledge `notes/<uuid>.md`. Front matter keys: `id`, `created` (ISO 8601), `day`, `weight`, `mood`, then `extraFrontMatter` keys in original order.

- [ ] **Step 1:** Write tests: `testEncodeDecodeRoundTrip` (Personal day with weight 72.5, mood 7, Russian body), `testDecodeKeepsUnknownKeys` (front matter `tags: x` and no weight → `extraFrontMatter["tags"] == "x"`, `weight == nil`, re-encode contains `tags: x`), `testDayReturnsSameNoteForSameDate` (save day "2026-12-06", call `day("2026-12-06")` again → same `id`), `testSpacesAreSeparate` (save in Knowledge → `all(in: .personal)` empty), `testLegacyMigrationMovesEntriesIntoPersonalDays` (two legacy entries on the same date → one day file whose body contains both texts in time order, returns 2).
- [ ] **Step 2:** Run `swift test --filter StorageTests` → FAIL.
- [ ] **Step 3:** Implement. Writes are atomic. `all(in:)` ignores files that fail to decode instead of throwing.
- [ ] **Step 4:** Run `swift test` → PASS.
- [ ] **Step 5:** Commit `feat(storage): add per-space file repository and legacy migration`.

#### Task 2: Decisions, extraction index, linker

**Files:**
- Create: `Sources/DiaryCore/Linking/Decisions.swift`, `Sources/DiaryCore/Linking/ExtractionIndex.swift`, `Sources/DiaryCore/Linking/Linker.swift`
- Test: `Tests/DiaryCoreTests/LinkingTests.swift`

**Interfaces:**
- Consumes: `SpacePaths` (Task 1), `ExtractedEntity`, `DiaryGraph`, `Mention`, `UnresolvedMention` (Task 0).
- Produces:
  ```swift
  public struct Decisions: Codable, Equatable, Sendable {
      public var aliases: [String: UUID]        // lowercased surface or name → entity
      public var rejected: Set<String>          // lowercased name; never auto-linked again in this space
      public mutating func resolve(_ name: String, to entityID: UUID)
      public mutating func reject(_ name: String)
  }
  public final class DecisionStore {
      public init(url: URL)
      public func load() -> Decisions           // missing file → empty
      public func save(_ decisions: Decisions) throws
  }
  public final class ExtractionIndex {
      public init(directory: URL)
      public func cached(for note: Note) -> [ExtractedEntity]?          // nil if body hash changed
      public func store(_ entities: [ExtractedEntity], for note: Note) throws   // .index/<note-id>.json, SHA-256 of body
      public func remove(noteID: UUID) throws
  }
  public enum Linker {
      public static func apply(_ extracted: [ExtractedEntity], to note: Note,
                               graph: inout DiaryGraph, decisions: Decisions)
      public static func undoLink(entityID: UUID, noteID: UUID,
                                  graph: inout DiaryGraph, decisions: inout Decisions)
      public static func removeNote(_ noteID: UUID, graph: inout DiaryGraph)
  }
  ```
- Rules for `apply` (spec §7, §8a), in order, per extracted entity:
  1. Remove all existing `mentions` and `unresolvedMentions` of this note first.
  2. Name or surface in `decisions.rejected` → skip.
  3. `decisions.aliases[surface.lowercased()]` or `[name.lowercased()]` → mention that entity.
  4. Entities with the same name or alias (case-insensitive) and same kind: exactly 1 → mention; 0 → create entity silently and mention it; ≥2 → `UnresolvedMention` with candidates.
  5. `undoLink` removes the mention and adds the name to `rejected`.
  6. Entities left with no mentions are removed.

- [ ] **Step 1:** Write tests: `testNewEntityIsCreatedSilently`, `testAmbiguousNameBecomesSuggestion` (two people "Бекзат" alias "Бека" and "Бекарыс" alias "Бека" → one `UnresolvedMention`, no mention), `testAliasMatchIsCaseAndFormInsensitive` (alias "в мексике" → existing "Мексика"), `testReapplyDropsStaleMentions`, `testRejectedNameIsNeverRelinked` (undo, then apply same extraction → no mention), `testOrphanEntityIsRemoved`, `testIndexInvalidatesOnBodyChange`, `testDecisionsSurviveNoteDeletion`.
- [ ] **Step 2:** Run `swift test --filter LinkingTests` → FAIL.
- [ ] **Step 3:** Implement per rules above.
- [ ] **Step 4:** Run `swift test` → PASS.
- [ ] **Step 5:** Commit `feat(linking): add decisions, extraction index and linker`.

### Track Interface (teammate "ui", worktree `../diary-ui`)

Codes against `NoteRepository` using `InMemoryNoteRepository` and `StubExtractor`; the lead swaps in real ones in Task 7.

#### Task 3: App shell, spaces, Today, notes, editor, trackers

**Files:**
- Create: `Sources/DiaryCore/Trackers/TrackerSeries.swift`, `Sources/DiaryCore/Search/NoteSearch.swift`, `Sources/DiaryApp/Views/SearchView.swift`, `Sources/DiaryApp/Views/EntityCardView.swift`, `Sources/DiaryApp/AppModel.swift`, `Sources/DiaryApp/Views/SidebarView.swift`, `Sources/DiaryApp/Views/TodayView.swift`, `Sources/DiaryApp/Views/NotesListView.swift`, `Sources/DiaryApp/Views/NoteEditorView.swift`, `Sources/DiaryApp/Views/SuggestionsBar.swift`, `Sources/DiaryApp/Views/TrackersView.swift`
- Modify: `Sources/DiaryApp/DiaryApp.swift`
- Delete: `Sources/DiaryApp/ContentView.swift`, `Sources/DiaryApp/DiaryViewModel.swift`
- Test: `Tests/DiaryCoreTests/TrackerSeriesTests.swift`, `Tests/DiaryCoreTests/NoteSearchTests.swift`

**Interfaces:**
- Consumes: `Note`, `NoteRepository`, `InMemoryNoteRepository`, `Space`, `DiaryGraph`, `UnresolvedMention` (Task 0).
- Produces:
  ```swift
  public enum TrackerRange: Sendable { case week, month, year }
  public struct TrackerPoint: Equatable, Sendable { public let day: String; public let weight: Double?; public let mood: Int? }
  public enum TrackerSeries {
      public static func points(from notes: [Note], range: TrackerRange, endingOn day: String) -> [TrackerPoint]
  }
  @MainActor final class AppModel: ObservableObject {
      init(repository: NoteRepository, graphs: [Space: DiaryGraph])
      @Published var space: Space
      @Published var section: Section            // enum Section { today, notes, graph, search, newNote }
      @Published var selectedNoteID: UUID?
      func noteChanged(_ note: Note)              // saves; Task 7 hooks extraction here
      var onNoteSaved: ((Note) -> Void)?          // Task 7 sets this
      var graphView: (Space) -> AnyView           // Task 5 view injected by Task 7; placeholder until then
  }
  ```
- Sidebar per spec §8a: Personal → Today, Days, Graph, Search; Knowledge → New note, Notes, Graph, Search. Space switch at the top, one click.
- Today: day editor + two fields `Weight` (kg, decimal) and `Mood` (1–10 stepper), autosave 1 s after typing stops.
- Suggestions bar under the editor: one chip per `UnresolvedMention` of the note, one-tap choice of candidate or "New"; closures `onResolve(mentionID, entityID?)`, `onDismiss(mentionID)`. Never modal.
- Search: `public enum NoteSearch { public static func search(_ query: String, in notes: [Note]) -> [Note] }` — case- and diacritic-insensitive substring over body, current space only, newest first.
- Entity card: `EntityCardView(entity: DiaryEntity, mentions: [(Note, String)], onOpen: (Note) -> Void)` — entity name, kind, and every note that mentions it with the paragraph as excerpt (spec §8a). Opened from a graph click.
- Trackers view: Swift Charts line for weight and mood, segmented Week / Month / Year.

- [ ] **Step 1:** Write `TrackerSeriesTests`: `testWeekHasSevenPointsEndingOnDay` (7 points, last `day == "2026-12-06"`, days without a note have `nil` values), `testIgnoresKnowledgeNotes`; `NoteSearchTests`: `testSearchIsCaseInsensitive` ("мексика" finds "Мексике"), `testEmptyQueryReturnsNothing`.
- [ ] **Step 2:** Run `swift test --filter TrackerSeriesTests` → FAIL.
- [ ] **Step 3:** Implement `TrackerSeries`, then the views and `AppModel` with `InMemoryNoteRepository`.
- [ ] **Step 4:** Run `swift test` → PASS; `swift build` → success; `swift run DiaryApp` and check by hand: switch spaces, type in Today, set weight/mood, restart-free chart update.
- [ ] **Step 5:** Commit `feat(ui): add two-space shell, Today, notes, editor and trackers`.

#### Task 4: Quick capture

**Files:**
- Create: `Sources/DiaryApp/QuickCapture/HotKey.swift`, `Sources/DiaryApp/QuickCapture/QuickCapturePanel.swift`
- Modify: `Sources/DiaryApp/DiaryApp.swift` (menu bar extra + hotkey registration)

**Interfaces:**
- Consumes: `AppModel.noteChanged(_:)`.
- Produces: `final class HotKey { init(keyCode: UInt32, modifiers: UInt32, action: @escaping () -> Void) }` (Carbon `RegisterEventHotKey`, no dependency). Default shortcut ⌥⌘N.
- Panel: floating `NSPanel`, one multi-line field, Enter saves a new Knowledge note and closes, Shift+Enter new line, Esc closes. Empty or whitespace-only text is not saved. Saving never waits for extraction.

- [ ] **Step 1:** Implement; `swift build` → success.
- [ ] **Step 2:** Manual check with `swift run DiaryApp`: press ⌥⌘N from another app, type "Канело из Мексики", Enter → note appears in Knowledge → Notes; empty Enter saves nothing.
- [ ] **Step 3:** Commit `feat(ui): add global quick capture`.

### Track Graph (teammate "graph", worktree `../diary-graph`)

#### Task 5: Graph snapshot, force layout, graph view

**Files:**
- Create: `Sources/DiaryCore/GraphView/GraphSnapshot.swift`, `Sources/DiaryCore/GraphView/ForceLayout.swift`, `Sources/DiaryApp/Graph/GraphCanvasView.swift`
- Test: `Tests/DiaryCoreTests/GraphSnapshotTests.swift`, `Tests/DiaryCoreTests/ForceLayoutTests.swift`

**Interfaces:**
- Consumes: `DiaryGraph`, `Mention`, `Note` (Task 0).
- Produces:
  ```swift
  public struct GraphNode: Identifiable, Equatable, Sendable {
      public enum Kind: Sendable { case note, entity(EntityKind) }
      public let id: UUID; public let label: String; public let kind: Kind; public let degree: Int
  }
  public struct GraphEdge: Equatable, Sendable { public let from: UUID; public let to: UUID }
  public struct GraphSnapshot: Equatable, Sendable {
      public let nodes: [GraphNode]; public let edges: [GraphEdge]
      public static func build(graph: DiaryGraph, notes: [Note]) -> GraphSnapshot
  }
  public final class ForceLayout {
      public init(snapshot: GraphSnapshot, seed: UInt64)
      public private(set) var positions: [UUID: CGPoint]
      public func step(count: Int)
      public func pin(_ id: UUID, at: CGPoint?)          // drag
  }
  struct GraphCanvasView: View { init(snapshot: GraphSnapshot, onOpen: (GraphNode) -> Void) }
  ```
- Nodes = notes (label: day "2026-12-06" or first line, max 40 chars) and entities (label: name). Edges = mentions (note ↔ entity), deduplicated. Degree = edge count.
- Look (spec §2.4): grey dots (`.secondary`), radius `3 + 2·sqrt(degree)`, thin light-grey lines, labels under dots in small grey text, labels hidden when zoomed out below 0.6. Pan, pinch/scroll zoom, drag a node (pins while dragging), click → `onOpen`. Hovered node and its neighbours highlighted, others faded.
- Layout: repulsion + spring edges + weak centering, Barnes–Hut quadtree so 3,000 nodes stay above 30 fps on M4. Deterministic for a given seed. (Using the MIT library Grape instead is allowed only with the owner's OK via the lead.)

- [ ] **Step 1:** Write tests: `testSnapshotLinksNoteAndEntity` (1 note, 2 mentions → 3 nodes, 2 edges, note degree 2), `testDuplicateMentionsGiveOneEdge`, `testLayoutIsDeterministicForSeed`, `testConnectedNodesEndCloserThanUnconnected` (after 300 steps), `testThreeThousandNodesStepUnder30ms` (performance: 1 step of a 3,000-node / 6,000-edge random graph `measure` < 0.03 s in release: `swift test -c release --filter ForceLayoutTests`).
- [ ] **Step 2:** Run `swift test --filter "GraphSnapshotTests|ForceLayoutTests"` → FAIL.
- [ ] **Step 3:** Implement snapshot, layout, then `GraphCanvasView` (SwiftUI `Canvas` + `TimelineView` while the layout is still moving).
- [ ] **Step 4:** Run tests → PASS; manual check in a SwiftUI preview or temporary window with a random 500-node snapshot.
- [ ] **Step 5:** Commit `feat(graph): add Obsidian-like force-directed graph view`.

### Track Model (teammate "model", worktree `../diary-model`)

#### Task 6: Model benchmark spike (spec §8)

**Files:**
- Create: `spike/model-bench/notes.jsonl`, `spike/model-bench/gold.jsonl`, `spike/model-bench/prompt_personal.md`, `spike/model-bench/prompt_knowledge.md`, `spike/model-bench/bench.py`, `spike/model-bench/README.md`, `docs/spike/2026-12-model-bench-report.md`

**Interfaces:**
- Produces for Task 8: the chosen MLX model id, the two prompts, and the JSON output schema `{"entities":[{"name":str,"surface":str,"kind":str,"paragraph":int}]}` with `kind` from `EntityKind` raw values.

- Data: 50 synthetic notes in Russian (no real diary text): 25 Personal (people incl. two "Бека", projects, inflected names, "вчера"), 25 Knowledge (countries, people, concepts across subjects, adjective forms like "мексиканский"). `gold.jsonl` holds the expected canonical entities per note.
- Candidates: 2–3 instruction models of 7–9B with good Russian, 4-bit, available as MLX conversions. Python `mlx-lm` in `spike/model-bench/.venv`. **Ask the lead before `pip install` and before each model download.**
- Metrics per model: entity precision and recall (match on lowercased canonical name + kind), share of valid JSON, seconds per note, peak RAM.
- Pass bar (spec §8a): precision ≥ 0.95 for the matches that would be linked silently; overall precision ≥ 0.70. If none passes, say so: the app ships with exact/alias matching plus suggestions.

- [ ] **Step 1:** Write the dataset and gold set; `python3 bench.py --check-data` validates both files (50 notes, every gold kind is a valid `EntityKind`).
- [ ] **Step 2:** After the owner's OK, set up the venv and download the candidates.
- [ ] **Step 3:** `python3 bench.py --model <id>` for each candidate → table row.
- [ ] **Step 4:** Write the report: table, winner, prompt changes tried, failure examples.
- [ ] **Step 5:** Commit `docs(spike): add on-device model benchmark` (no weights committed).

---

## Phase 2 — Lead, after merging all tracks into `main`

### Task 7: Integration

**Files:**
- Create: `Sources/DiaryCore/Linking/ExtractionCoordinator.swift`
- Modify: `Sources/DiaryApp/DiaryApp.swift`, `Sources/DiaryApp/AppModel.swift`
- Test: `Tests/DiaryCoreTests/ExtractionCoordinatorTests.swift`

**Interfaces:**
- Consumes: everything above.
- Produces:
  ```swift
  public actor ExtractionCoordinator {
      public init(paths: SpacePaths, extractor: EntityExtractor, debounce: Duration = .seconds(2))
      public func noteChanged(_ note: Note)            // debounced per note; uses ExtractionIndex cache
      public func noteDeleted(_ note: Note)
      public func graph(for space: Space) -> DiaryGraph
      public var onGraphChanged: (@Sendable (Space, DiaryGraph) -> Void)?
  }
  ```

- [ ] **Step 1:** Tests with `StubExtractor`: `testDebouncedChangesExtractOnce`, `testCachedNoteIsNotReExtracted`, `testGraphIsWrittenPerSpace` (Personal note never appears in Knowledge graph).
- [ ] **Step 2:** Run → FAIL. **Step 3:** Implement. **Step 4:** Run `swift test` → PASS.
- [ ] **Step 5:** Wire: `FileNoteRepository(paths: .init(root: SpacePaths.defaultRoot()))`, run `LegacyMigration` once if `DiaryApp/entries/` exists, `AppModel.onNoteSaved` → coordinator, graph view from Task 5, suggestions → `Decisions` + `Linker`.
- [ ] **Step 6:** Manual end-to-end: write "Канело из Мексики" in Knowledge → nodes Канело, Мексика in the Knowledge graph only; write about two "Бека" in Personal → suggestion chip; undo a link → it does not return.
- [ ] **Step 7:** Commit `feat: integrate storage, linking, UI and graph`.

### Task 8: MLX extractor

**Files:**
- Create: `Sources/DiaryCore/Extraction/MLXExtractor.swift`, `Sources/DiaryCore/Extraction/ModelDownloader.swift`
- Modify: `Package.swift` (add `mlx-swift-examples` products for LLM inference — owner's OK required), `Sources/DiaryApp/DiaryApp.swift` (use `MLXExtractor` when the model is present, `StubExtractor` otherwise)
- Test: `Tests/DiaryCoreTests/MLXExtractorParsingTests.swift`

**Interfaces:**
- Consumes: model id, prompts and JSON schema from Task 6.
- Produces: `public struct MLXExtractor: EntityExtractor { public init(modelDirectory: URL, personalPrompt: String, knowledgePrompt: String) }`, `static func parse(_ json: String) -> [ExtractedEntity]` (invalid JSON → `[]`, unknown kind → dropped).
- Model loads on first use and unloads after 5 minutes idle. First run shows download progress; weights live in Application Support, never in iCloud.

- [ ] **Step 1:** Parsing tests: valid output, output wrapped in prose / code fences, unknown kind, invalid JSON.
- [ ] **Step 2–4:** FAIL → implement → PASS.
- [ ] **Step 5:** Manual: same end-to-end as Task 7 with the real model; check RAM in Activity Monitor (< 6 GB for the app).
- [ ] **Step 6:** Commit `feat(ai): add on-device MLX entity extractor`.

### Deferred to the next plan

Semantic "same idea in another subject" suggestions with an on-device embedding model (spec §7, Entities). They need the extractor and graph in place first; planned separately after Task 8.

### Task 9: Final review and README

- [ ] Review the whole branch against spec §2, §4, §8a and the Review Focus list.
- [ ] Update README status table (what works now). Keep it short.
- [ ] `swift test` green, CI green. Commit `docs: update README for two-space release`. No push without the owner's OK.
