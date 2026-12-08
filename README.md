<div align="center">

<img src="docs/banner.svg" alt="diary: a private AI diary for projects and life, stored as plain Markdown" width="100%" />

# diary: write freely, let the app find the connections

**A local-first diary for projects and life. Your entries stay plain Markdown on your device; the app links the people, projects and feelings in them.**

<p align="center">
  <img src="https://img.shields.io/badge/Status-Early_prototype-E4A11B?style=for-the-badge" alt="Early prototype" />
  <img src="https://img.shields.io/badge/License-MIT-1F1B16?style=for-the-badge" alt="MIT license" />
  <a href="https://github.com/astmirzhan/diary-app/actions/workflows/test.yml"><img src="https://img.shields.io/github/actions/workflow/status/astmirzhan/diary-app/test.yml?branch=main&style=for-the-badge&label=Tests" alt="Tests" /></a>
</p>

<p align="center">
  <img src="https://img.shields.io/badge/Swift-6.2-F05138?style=for-the-badge&logo=swift&logoColor=white" alt="Swift 6.2" />
  <img src="https://img.shields.io/badge/SwiftUI-macOS_14_·_iOS_17-0A84FF?style=for-the-badge&logo=apple&logoColor=white" alt="SwiftUI" />
  <img src="https://img.shields.io/badge/Storage-Markdown_·_local-7A6E60?style=for-the-badge&logo=markdown&logoColor=white" alt="Markdown, stored locally" />
  <img src="https://img.shields.io/badge/Obsidian-readable-7C3AED?style=for-the-badge&logo=obsidian&logoColor=white" alt="Readable in Obsidian" />
</p>

</div>

---

## 📓 The idea

Most journaling apps make you choose: write freely, or keep things organised with tags, links and folders.
This one keeps the writing free. You type about your day, your projects, the people around you, how you feel,
and the app works out who and what you mean, building a graph of your life in the background.

| | |
| --- | --- |
| **Plain files** | Every entry is a `.md` file with a small front matter block. Open the folder in Obsidian or any editor |
| **Private by default** | Entries live on your device. AI runs locally, nothing is sent anywhere |
| **No manual linking** | No `[[links]]` or tags to maintain; people and projects are recognised from the text |
| **Asks, not guesses** | Two friends with the same name? The app records the mention as unresolved and asks which one you meant |

## 🚦 Status

Early prototype. What works today:

| | Feature |
| --- | --- |
| ✅ | Two separate spaces: **Personal** (one page per day, weight and mood 1–10 with charts) and **Knowledge** (short notes) |
| ✅ | Plain Markdown files; front matter keys added in Obsidian survive a save; file names are never changed |
| ✅ | Entities linked automatically: exact name or alias → silent link, several candidates → one-tap suggestion |
| ✅ | Every link can be undone, and an undone or rejected name is never linked again |
| ✅ | Obsidian-like graph per space (force layout, pan, zoom, drag), entity card with every mention |
| ✅ | Global quick capture ⌥⌘N for a Knowledge note |
| ✅ | On-device model (gemma-2-9b, MLX, ~5 GB): nothing leaves the Mac |
| 🔜 | "Same idea in another subject" suggestions with on-device embeddings |
| 🔜 | iCloud sync (needs a signed app) and an iPhone app |

Model benchmark on 50 synthetic notes: silent links 97% correct, all extracted entities 69% correct
([report](docs/spike/2026-12-model-bench-report.md)). Without the model, only exact name or alias matches link silently; new names come as suggestions.

## 🧩 How it works

```mermaid
%%{init: {"theme": "base", "themeVariables": {"primaryColor": "#F6F2EA", "primaryTextColor": "#1F1B16", "primaryBorderColor": "#7A6E60", "lineColor": "#7A6E60", "secondaryColor": "#FFFFFF", "tertiaryColor": "#EFE8DA", "fontFamily": "monospace"}}}%%
flowchart LR
  subgraph App["🖥️ DiaryApp · SwiftUI"]
    UI["Today · Notes · Graph · Search"]
  end
  subgraph Core["📦 DiaryCore"]
    Repo["FileNoteRepository<br/>.md per space"]
    Coord["ExtractionCoordinator<br/>debounced, cached"]
    Link["Linker + decisions"]
  end
  AI["🧠 DiaryAI<br/>MLX model (optional)"]
  Disk[("📁 Application Support/DiaryApp<br/>Personal/ · Knowledge/")]
  UI --> Repo --> Disk
  UI --> Coord --> Link --> Disk
  Coord --> AI
```

```
DiaryApp/
  Personal/  days/2026-12-06.md   decisions.json   .index/ (graph, cache)
  Knowledge/ notes/<id>.md         decisions.json   .index/
```

A day note:

```markdown
---
id: 6F1C2B7E-0D4A-4C1F-9B57-3E2D8C1FA92E
created: 2026-12-06T09:30:00Z
day: 2026-12-06
weight: 72.5
mood: 7
---

Went for a run with Alex this morning.
```

`decisions.json` holds your answers and is never rebuilt. Keep `.index/` too: it holds the graph your answers point to.

## 🛠️ Run it

Requires macOS 14+ and Xcode 26 (Swift 6.2).

```bash
swift test           # DiaryCore tests
swift run DiaryApp   # app; the model needs the xcodebuild build below
```

The model needs Metal shaders, which only `xcodebuild` compiles:

```bash
xcodebuild -downloadComponent MetalToolchain   # once
xcodebuild -scheme DiaryApp -destination 'platform=macOS' -derivedDataPath .build/xcode build
.build/xcode/Build/Products/Debug/DiaryApp
```

`DIARY_ROOT` and `DIARY_MODEL_DIR` override the notes and model folders for development.

## 🤝 Contributing

Ideas and issues are welcome. The project is small and moving fast, so open an issue before a large pull request.

<div align="center">

**diary** · MIT · your life, in plain text 📓

</div>
