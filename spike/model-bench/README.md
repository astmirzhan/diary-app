# Model benchmark spike

Throwaway benchmark for choosing the on-device entity-extraction model (spec section 8).

- `notes.jsonl`: 50 synthetic Russian notes (25 personal, 25 knowledge). No real diary text.
- `gold.jsonl`: expected canonical entities per note (`name`, `kind`, `paragraph`).
- `prompt_personal.md`, `prompt_knowledge.md`: system prompts. Output schema:
  `{"entities":[{"name","surface","kind","paragraph"}]}` with `kind` from `EntityKind`.
- `bench.py`: harness.

## Usage

```
python3 bench.py --check-data          # stdlib only
python3 -m venv .venv && .venv/bin/pip install mlx-lm
.venv/bin/python bench.py --model mlx-community/<model> [--limit N]
```

Results go to `results/<model>.json` (raw outputs included).

## Metrics

- precision / recall: match on lowercased canonical name + kind, per note.
- silent precision: among predictions that exactly match some gold entity anywhere in the set
  (the "existing entity" registry), the share that are correct for that note. Pass bar 0.95.
- overall precision pass bar 0.70.
- valid JSON share, seconds per note, peak RAM (MLX).

Models and the venv are git-ignored.
