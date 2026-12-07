# diary: two spaces, auto-linked graph — design

Date: 2026-12-06 · Status: draft for approval

## 1. Intent and why

The owner wants to write freely and have the connections appear by themselves.

Today he does not keep notes at all, because in Obsidian he has to link and
structure everything by hand, and switching between vaults means digging into
folders. Unlinked notes are "dust": facts that never connect to anything.
Knowledge is built by connections: "cocaine is produced in Mexico", "Canelo is
from Mexico", "El Chapo is a Mexican drug lord" are three different topics that
meet in one node, *Mexico*.

The app is a native Mac app (iPhone later) with two separate spaces:

- **Personal**: a daily diary of life and projects, with people, days, projects,
  daily weight and mood.
- **Knowledge**: short notes of facts and things he knows (history, psychology,
  geography, sport, …).

In both spaces he writes plain text, and a local AI extracts entities (people,
places, projects, concepts) and links notes through them. The result is shown as
a graph that looks and feels like Obsidian's graph view, and he can navigate
through it.

Primary user: the owner himself. Secondary: portfolio and an open-source
project (MIT). Not built to make money.

## 2. Goals

1. Writing never requires manual links, tags or folders.
2. Two spaces, switched with one click in the sidebar. Each space has its own
   notes, its own entities and its own graph. Nothing is shared between them.
3. Entities are extracted from free text by an on-device model and become graph
   nodes. Notes attach to the entities they mention.
4. The graph view: grey dots with labels, thin lines, node size by number of
   connections, pan, zoom, drag, click a node to open it. Plain and minimal,
   like Obsidian's graph (see screenshots in the conversation, 2026-12-06).
5. Few wrong links. Quality matters more than speed.
6. Personal space: one page per day ("Today"), plus numeric fields for weight
   and mood (1–10), with charts over week / month / year.
7. Knowledge space: short separate notes (one or a few facts each), plus a
   global hotkey for quick capture without opening the main window (like Ayeka).
8. All data and all AI processing stay on the device. Storage syncs through the
   user's own iCloud.

## 3. Non-goals (for this version)

- iPhone app (comes later from the same `DiaryCore`, only if the Mac app is good).
- Links between the two spaces. Explicitly decided: fully separate.
- Cloud AI, accounts, own server, paid sync.
- Voice input, Granola-style summarisation.
- AI chat / question answering over the notes.
- Importing PDFs, slides, photos of handwritten notes.
- Manual graph editing (drawing nodes/edges by hand).

## 4. Anti-goals (would make it a failure even if it works)

- A graph full of wrong or junk links. One confidently wrong link costs more
  trust than ten missing ones.
- Writing gets slower or interrupted by the AI (blocking dialogs, waiting for
  the model before you can keep typing).
- Notes locked in a private format. Files must stay readable Markdown.
- Personal entries leaking into the knowledge space or vice versa.

## 5. Constraints

- Target machine: MacBook Air M4, 16 GB RAM. The model, the app and normal work
  (Xcode, browser) must fit together.
- macOS 14+, Swift / SwiftUI, Swift Package Manager (existing prototype).
- Main language of entries: Russian (Kazakh and English words may appear).
- Open source, MIT. **No code taken from Obsidian** (closed source, its licence
  forbids it); only the look and behaviour are reproduced, using open techniques
  (force-directed layout).
- Model weights are not committed to the repo; they are downloaded on first run.

## 6. Approaches considered

| | Approach | Trade-off |
|---|---|---|
| **A (chosen)** | Native SwiftUI Mac app on top of the current prototype; model embedded in the app (MLX); own graph view | Most work, but the only option that removes the Obsidian pain (folders, vault switching), gives quick capture, trackers, and an iPhone path |
| B | Obsidian plugin that auto-inserts `[[links]]` via a local model; Obsidian draws the graph | Fastest, graph for free; keeps everything he dislikes about Obsidian, no own iPhone app, needs Ollama running separately |
| C | Native app, model run by a separate program (Ollama / LM Studio) | Easy to swap models; extra background program, does not work on iPhone |

Chosen by the owner on 2026-12-06: **A**.

## 7. Decided parts of the how

### Spaces and storage
- Root folder in iCloud Documents (fallback Application Support, as today), one
  sub-folder per space: `Personal/`, `Knowledge/`.
- Each space folder holds its own Markdown notes and its own graph index.
- Personal notes: one file per day, `Personal/days/YYYY-MM-DD.md`.
- Knowledge notes: one file per note, `Knowledge/notes/<id>.md`.
- Front matter keeps `id` and `created` (as today); personal days also keep
  `weight` and `mood`.
- The graph index (entities, aliases, mentions, pending suggestions) is derived
  data and can be rebuilt from the Markdown files.

### Sidebar
```
┌──────────────┬──────────────────────────────────┐
│ ● Personal   │                                  │
│ ○ Knowledge  │        graph / editor            │
│ ──────────── │                                  │
│ Today        │                                  │
│ Notes        │                                  │
│ Graph        │                                  │
│ Search       │                                  │
└──────────────┴──────────────────────────────────┘
```

### Linking rules (already decided 2026-11-18, extended to both spaces)
- Confident match to an existing entity → link silently, with undo.
- Ambiguous ("Beka" → Bekzat / Bekarys) or new entity → a non-blocking one-tap
  suggestion under the note ("Mexico — link?", "Beka is: Bekzat / Bekarys / new").
- The answer is remembered as an alias; never asked twice.
- Unanswered suggestions stay pending and never block writing.
- Extraction runs after the user pauses typing / on save, in the background.

### Entities
- Personal: people, projects, places, topics.
- Knowledge: people, places/countries, organisations, concepts/techniques,
  resources/things, events, subjects (e.g. history, psychology).
- Normalisation: inflected and adjective forms map to one entity
  ("мексиканский", "в Мексике" → Mexico).
- Notes are linked through shared entities. Semantic links between notes about
  the same idea in different subjects (the history/psychology "same technique"
  example) are found with a small on-device embedding model and shown as
  suggestions, not silent links.

### AI
- On-device only. A 7–8B instruction model, 4-bit, run through MLX inside the
  app (≈5 GB RAM), returning entities as structured JSON.
- Plus a small multilingual embedding model for semantic similarity.
- Exact models are chosen by a benchmark (see §8), not fixed here.

### Personal trackers
- Weight (kg, decimal) and mood (1–10) entered as numbers on the day page.
- Charts: week / month / year.

### Quick capture
- Global hotkey opens a small floating input; Enter saves a new Knowledge note.

### Graph view
- Force-directed layout, Obsidian-like look. Node size by degree. Click opens
  the entity card: all notes that mention it.

## 8. First step: model spike

Before building the UI, a throwaway benchmark:
- 40–60 synthetic notes in Russian (no real diary data), half personal, half
  knowledge, with a hand-labelled gold set of entities and links.
- Compare 2–3 candidate 7–8B models in MLX: precision of links (primary metric,
  per anti-goal), recall, speed per note, RAM.
- Decide the model and the confidence threshold for "silent link" vs "suggest".

## 8a. Decisions made after the builder check (builder's calls, owner may override)

- **What "confident" means.** The model's self-reported confidence is not trusted.
  A link is made silently only when an extracted entity, after normalisation,
  matches an existing entity name or a remembered alias exactly. Every other
  case (fuzzy match, several candidates, semantic similarity) is a suggestion.
  **Brand-new entities** (owner's decision, 2026-12-06): created immediately
  and silently in both spaces, with undo. Confirmation is kept only for
  ambiguous cases (several candidates, similar names, semantic links).
  To be revisited after real use.
- **Benchmark pass bar.** Silent links: precision ≥ 95% on the gold set.
  Suggestions: precision ≥ 70% (a wrong suggestion only costs a tap). If no
  model passes, ship with exact/alias matching plus suggestions only.
- **Unit of linking in Personal.** A mention belongs to the day note and keeps
  the paragraph it came from. The entity card lists days with that paragraph
  as an excerpt. No span anchors inside the editor.
- **User decisions are not derived data.** Answered suggestions, aliases,
  rejected and undone links are stored in `<space>/decisions.json`, synced via
  iCloud, never rebuilt. Re-extraction never overrides a decision. An alias
  survives deletion of the note it came from. When the text that produced a
  mention is edited or deleted, the mention is dropped on the next extraction.
- **Index and sync.** The extraction result is cached per note in a sidecar
  file (`<space>/.index/<note-id>.json`, keyed by a hash of the note text), so
  each file is written by one note only and iCloud conflicts stay rare. A
  second device reuses synced sidecars and re-extracts only changed notes.
  Expected scale for v1: up to ~5,000 notes per space.
- **Model lifecycle.** First-run download of the weights (several GB) with
  progress. The model loads on demand and unloads after ~5 minutes idle.
  Quick capture saves the note immediately; extraction runs later, so the
  hotkey never waits for the model. The app may stay resident (menu bar) for
  the hotkey.
- **Extraction per space.** Fixed entity type lists per space (§7), separate
  prompts. People in Personal and people in Knowledge never share resolution.
- **Navigation per space.** Personal: Today, Days (list), Graph, Search.
  Knowledge: New note, Notes (list), Graph, Search. No "Today" in Knowledge.
- **Prototype.** Keep `DiaryEntry`, `EntryStore` storage logic and the graph
  model types where they fit; the rule-based `GraphExtractor` is replaced.
  Existing flat entries migrate into `Personal/days/`.

## 9. Left to the builder

- Graph rendering technique (native SwiftUI Canvas with a force layout such as
  Grape, or a WKWebView with an open-source JS library), as long as it looks
  and behaves as in §2.4 and stays smooth at a few thousand nodes.
- Index format (JSON vs SQLite).
- Exact model download / caching flow.
- Hotkey default, chart library, search implementation.
- Migration of the prototype's existing flat entries into `Personal/`.

## 8b. Owner decisions after the benchmark (2026-12-07)

- **Model ships.** gemma-2-9b-it-4bit (MLX) scored silent-link precision 0.968 (bar 0.95, met)
  and overall precision 0.692 (bar 0.70, missed by 0.008, within noise on 50 notes). The owner
  chose to ship it anyway, installed by default. Cost: about 3 in 10 extracted entities are
  wrong; each can be unlinked in one tap. Follow-up: re-measure on a few dozen real notes.
- **Without the model** (not downloaded, or failed to load) linking follows the §8a fallback:
  exact name/alias matches link silently, every new name is only a suggestion.

