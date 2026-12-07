# On-device model benchmark (spec section 8)

Date: 2026-12-07. Harness: `spike/model-bench/` (`bench.py`, 50 synthetic Russian notes, 128 gold entities).
Hardware: M4, 16 GB, `mlx-lm` 0.29.1, greedy decoding, max 700 new tokens, Qwen3 with `enable_thinking=False`.
Matching: lowercased canonical name + kind, per note.

## Models

| Model | Download (HF, 4-bit) |
|---|---|
| `mlx-community/gemma-2-9b-it-4bit` | 5.22 GB |
| `mlx-community/Qwen3-8B-4bit` | 4.62 GB |

## Results

v1 = first prompts. v2 = prompts with "common mistakes" lists and two generic few-shot examples per space (current files).
Qwen3 was run on v1 only (one prompt round, Gemma first, by decision).

| Model | Prompt | Precision | Silent precision (links) | Recall | Valid JSON | s/note | Peak RAM |
|---|---|---|---|---|---|---|---|
| Gemma-2-9B | v1 | 0.695 | 0.988 (83) | 0.646 | 1.00 | 5.8 | 5.9 GB |
| Gemma-2-9B | v2 | 0.692 | 0.968 (93) | 0.709 | 1.00 | 8.7 | 6.1 GB |
| Qwen3-8B | v1 | 0.674 | 0.968 (94) | 0.717 | 1.00 | 5.5 | 5.1 GB |

Valid JSON is counted leniently (see Harness notes). Strictly, Qwen3 returned the wrong shape for 12 of 50 notes.
v2 has longer prompts, hence the slower s/note for Gemma.

## Pass bars (spec 8a)

- Silent-link precision >= 0.95: **met** by both models, both prompts.
- Overall precision >= 0.70: **missed by about 0.01 to 0.03** by every run (best 0.695, Gemma v1).
  On a 50-note set one note changes this by about 0.01, so this is a near miss, not a clear fail.

## Winner

**`mlx-community/gemma-2-9b-it-4bit` with the v2 prompts** (conditional).
- Silent precision 0.97, the primary metric (the anti-goal is wrong links), and it also gave the best v1 value (0.99).
- Always valid JSON in the requested wrapper; Qwen3 needed output repair.
- Recall 0.71, equal to Qwen3. Cost: 5.2 GB download, about 6 GB RAM, about 9 s per note in the background.
- Qwen3-8B is the fallback: smaller and faster, but v1 precision is lower (0.674) and it drifts in output format.

Recommendation for Task 8: use Gemma v2 for extraction, keep the 8a rule (silent link only on exact name/alias match),
and send everything else through suggestions. The overall-precision shortfall only affects suggestions (a wrong suggestion costs a tap).
Brand-new entities are created silently (owner decision), so junk entities will appear in the graph; the undo path matters.
Prompts: `spike/model-bench/prompt_personal.md`, `spike/model-bench/prompt_knowledge.md`.

## Prompt changes tried (one round, Gemma)

v1 false positives pointed at four patterns. v2 added general rules and two generic examples (not taken from the dataset):
1. Lemmatise (never return case forms or plurals); examples of inflected names.
2. List generic words that are not entities ("мама", "историки", "футбол", dates, colours, plain adjectives).
3. Kind guidance (country is a place, not an organisation; Latin names keep spelling; kind by role in the note).
4. An empty-list example per space.

Effect: recall 0.65 to 0.71, precision flat (0.695 to 0.692), silent precision 0.99 to 0.97 (more links, 83 to 93, so more chances to be wrong). Net: not an improvement on precision.

## False-positive categories (v2 Gemma unless noted)

1. **Over-extraction of generic or sub-entity words** (largest group): "дедлайн", "сессия", "врач", "мама" (p02), "историки", "кукуруза", "кухня", "хлорофилл", "сельское хозяйство", "обучение языкам".
2. **Kind confusion** (name right, kind differs from gold, counts as both a miss and an extra): "Римская империя" organisation vs place, "Казахское ханство" organisation vs place, "числа Фибоначчи" resource vs concept, "Ayeka" topic vs project, "Bloom" topic vs project, "Docker" organisation vs resource, "нейронная сеть" resource vs concept.
3. **Splitting or merging names**: "Даннинг" + "Крюгер" instead of one effect, "Гейзенберг" extracted as a person from "принцип Гейзенберга", "Эббингауз" plus a merged "кривая забывания эббингауза", "Парето" (Qwen3).
4. **Wrong canonical form / over-specific**: "дастан" as a place (p08), "Алие" not lemmatised (p19), "git rebase" instead of "git", "Джеймс Уэбб" person instead of the telescope (Qwen3 v1 also "инфракрасном диапазоне").
5. Qwen3 v1 only: much more junk on longer notes ("красный", "свет", "476 год", "вторжения", "политика").

Many of these are arguable rather than model errors (is "Европа" an entity? is "Римская империя" a place?). The gold set encodes one set of choices;
a second annotator would likely move precision by several points either way. Precision here measures agreement with my gold choices, not absolute quality.

## Harness notes

- Output shape: Qwen3 returned a bare array in 1 note, `[{"entities":[...]}]` in 11, and `[]` for an empty note.
  `parse_output` accepts these; recall and valid-JSON numbers depend on that. Gemma always used the requested wrapper.
- "Silent precision": among predictions that exactly match some gold entity anywhere in the set (the existing-entity registry),
  the share correct for that note. It is a proxy for exact-match linking, not a full simulation of the linker.
- Gemma has no system role; `bench.py` falls back to folding the system prompt into the user turn if the template rejects it.

## Overfitting caveat

- 50 notes, 128 entities, one annotator, one run per configuration at greedy decoding. Differences of 0.01 to 0.03 are noise.
- The v2 prompt was written after reading v1 failures on this same set. The examples are generic and not copied from it, but some tuning to the set's quirks
  (for instance the Latin project names, the "Бека" case) is possible. The only honest check is a fresh note set or real notes.
- Synthetic notes are cleaner and shorter than real diary text, so real precision is likely lower.
- Before shipping, re-measure on a few dozen real (private, local-only) notes and re-tune the silent-link rule if needed.

## Reproducing

```
cd spike/model-bench
python3 bench.py --check-data
.venv/bin/python bench.py --model mlx-community/gemma-2-9b-it-4bit
```
Raw outputs and per-note failures: `spike/model-bench/results/*.json` (v1 prompts and results in `results/v1/`). No weights are committed.
