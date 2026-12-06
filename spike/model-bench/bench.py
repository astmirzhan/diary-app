#!/usr/bin/env python3
"""Model benchmark for entity extraction (spec section 8).

  python3 bench.py --check-data            validate notes.jsonl and gold.jsonl (stdlib only)
  python3 bench.py --model <mlx-model-id>  run a model (needs mlx-lm in the venv)
"""
import argparse
import json
import re
import sys
import time
from pathlib import Path

HERE = Path(__file__).resolve().parent
KINDS = {"person", "project", "topic", "emotion", "place", "organisation",
         "concept", "resource", "event", "subject"}  # raw values of EntityKind
SPACES = {"personal", "knowledge"}


def load_jsonl(path):
    with open(path, encoding="utf-8") as f:
        return [json.loads(line) for line in f if line.strip()]


def norm(s):
    return " ".join(s.lower().replace("ё", "е").split())


def paragraphs(text):
    return [p for p in re.split(r"\n\s*\n", text.strip()) if p.strip()]


def check_data():
    notes = load_jsonl(HERE / "notes.jsonl")
    gold = load_jsonl(HERE / "gold.jsonl")
    errors = []
    if len(notes) != 50:
        errors.append(f"expected 50 notes, got {len(notes)}")
    for space in SPACES:
        c = sum(1 for n in notes if n.get("space") == space)
        if c != 25:
            errors.append(f"expected 25 {space} notes, got {c}")
    ids = [n["id"] for n in notes]
    if len(set(ids)) != len(ids):
        errors.append("duplicate note ids")
    if ids != [g["id"] for g in gold]:
        errors.append("gold ids do not match note ids (same order required)")
    by_id = {n["id"]: n for n in notes}
    for g in gold:
        n = by_id.get(g["id"])
        if not n:
            continue
        npar = len(paragraphs(n["text"]))
        for e in g["entities"]:
            if e["kind"] not in KINDS:
                errors.append(f"{g['id']}: invalid kind {e['kind']!r}")
            if not 0 <= e["paragraph"] < npar:
                errors.append(f"{g['id']}: paragraph {e['paragraph']} out of range")
            if not e["name"].strip():
                errors.append(f"{g['id']}: empty name")
    for n in notes:
        if n["space"] not in SPACES:
            errors.append(f"{n['id']}: invalid space")
    if errors:
        print("\n".join(errors))
        return 1
    total = sum(len(g["entities"]) for g in gold)
    print(f"OK: {len(notes)} notes, {total} gold entities")
    return 0


def parse_output(raw):
    """Return list of entity dicts, or None if the output is not valid schema JSON."""
    raw = raw.strip()
    raw = re.sub(r"^```(?:json)?|```$", "", raw, flags=re.M).strip()
    start, end = raw.find("{"), raw.rfind("}")
    if start < 0 or end < start:
        return None
    try:
        obj = json.loads(raw[start:end + 1])
        items = obj["entities"]
        out = []
        for e in items:
            out.append({"name": str(e["name"]), "surface": str(e.get("surface", "")),
                        "kind": str(e["kind"]), "paragraph": int(e["paragraph"])})
        return out
    except (ValueError, KeyError, TypeError):
        return None


def score(notes, gold, preds):
    """preds: id -> list of entities (None = invalid JSON). Match on (name, kind), per note."""
    registry = {(norm(e["name"]), e["kind"]) for g in gold for e in g["entities"]}
    tp = fp = fn = 0
    silent_total = silent_tp = 0
    name_only_tp = 0
    failures = []
    for g in gold:
        gold_set = {(norm(e["name"]), e["kind"]) for e in g["entities"]}
        gold_names = {k[0] for k in gold_set}
        pred = preds.get(g["id"]) or []
        pred_set = {(norm(e["name"]), e["kind"]) for e in pred if e["kind"] in KINDS}
        hit = pred_set & gold_set
        tp += len(hit)
        fp += len(pred_set - gold_set)
        fn += len(gold_set - pred_set)
        name_only_tp += len({k[0] for k in pred_set} & gold_names)
        # a prediction would link silently if it exactly matches an existing entity
        for k in pred_set & registry:
            silent_total += 1
            silent_tp += k in gold_set
        if pred_set != gold_set:
            failures.append({"id": g["id"], "missing": sorted(gold_set - pred_set),
                             "extra": sorted(pred_set - gold_set)})
    precision = tp / (tp + fp) if tp + fp else 0.0
    recall = tp / (tp + fn) if tp + fn else 0.0
    return {
        "precision": precision, "recall": recall,
        "silent_precision": silent_tp / silent_total if silent_total else 0.0,
        "silent_links": silent_total,
        "name_only_hits": name_only_tp,
        "failures": failures,
    }


def peak_gb(mx):
    for fn in (getattr(mx, "get_peak_memory", None),
               getattr(getattr(mx, "metal", None), "get_peak_memory", None)):
        if fn:
            return fn() / 1e9
    return float("nan")


def run_model(model_id, limit):
    from mlx_lm import load, generate  # lazy: only needed for --model runs
    import mlx.core as mx

    prompts = {s: (HERE / f"prompt_{s}.md").read_text(encoding="utf-8")
               for s in SPACES}
    notes = load_jsonl(HERE / "notes.jsonl")[: limit or None]
    gold = load_jsonl(HERE / "gold.jsonl")[: limit or None]
    model, tokenizer = load(model_id)
    preds, raws, times = {}, {}, []
    for n in notes:
        messages = [{"role": "system", "content": prompts[n["space"]]},
                    {"role": "user", "content": n["text"]}]
        prompt = tokenizer.apply_chat_template(messages, add_generation_prompt=True, tokenize=False)
        t0 = time.time()
        raw = generate(model, tokenizer, prompt=prompt, max_tokens=700, verbose=False)
        times.append(time.time() - t0)
        raws[n["id"]] = raw
        preds[n["id"]] = parse_output(raw)
        print(f"{n['id']} {times[-1]:.1f}s", file=sys.stderr)
    res = score(notes, gold, preds)
    res.update({
        "model": model_id,
        "valid_json": sum(p is not None for p in preds.values()) / len(preds),
        "sec_per_note": sum(times) / len(times),
        "peak_ram_gb": peak_gb(mx),
    })
    safe = re.sub(r"[^A-Za-z0-9_.-]+", "_", model_id)
    out = HERE / "results"
    out.mkdir(exist_ok=True)
    (out / f"{safe}.json").write_text(
        json.dumps({**res, "raw": raws}, ensure_ascii=False, indent=2), encoding="utf-8")
    print("| model | precision | silent precision | recall | valid JSON | s/note | peak RAM GB |")
    print("|---|---|---|---|---|---|---|")
    print(f"| {model_id} | {res['precision']:.2f} | {res['silent_precision']:.2f} "
          f"({res['silent_links']} links) | {res['recall']:.2f} | {res['valid_json']:.2f} "
          f"| {res['sec_per_note']:.1f} | {res['peak_ram_gb']:.1f} |")


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("--check-data", action="store_true")
    ap.add_argument("--model")
    ap.add_argument("--limit", type=int, default=0, help="run only the first N notes")
    a = ap.parse_args()
    if a.check_data:
        sys.exit(check_data())
    if a.model:
        run_model(a.model, a.limit)
        return
    ap.print_help()


if __name__ == "__main__":
    main()
