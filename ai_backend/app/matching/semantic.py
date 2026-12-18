"""Close matches for required skills the word rules missed, from a small sentence encoder (ONNX, CPU)."""

import json
import re
from functools import lru_cache
from pathlib import Path

import numpy as np

from app.catalog.skillnames import TOKEN, skill_aliases, skill_key
from app.catalog.skillnotes import NOTES, note
from app.core.config import get_settings
from app.ml.catalog import MODELS_DIR

MODEL_DIR = MODELS_DIR / "skill_encoder"
# Resume lines are short, so longer text only adds noise.
MAX_TOKENS = 64
MAX_SNIPPETS = 200
# A line must stay close to the skill with the skill's own words hidden.
SHARED_DROP = 0.1
# Another common skill may not fit the line clearly better.
MARGIN = 0.1
# About 15 MB of vectors.
_CACHE_LIMIT = 5000
_PLACEHOLDER = re.compile(r"\[(NAME|EMAIL|PHONE|ID|ADDRESS|LINK|PERSONAL DETAIL)\]")
_SENTENCE = re.compile(r"(?<=[.;!?])\s+")
_GENDERED = {"he": "they", "she": "they", "him": "them", "his": "their", "her": "their", "hers": "theirs",
             "himself": "themselves", "herself": "themselves", "mr": "", "mrs": "", "ms": "", "miss": "",
             "encik": "", "puan": "", "cik": ""}
_GENDER_WORD = re.compile(r"\b(" + "|".join(_GENDERED) + r")\b\.?", re.IGNORECASE)


class Encoder:
    def __init__(self, folder: Path):
        import onnxruntime as ort
        from tokenizers import Tokenizer

        self.config = {"pooling": "mean", "threshold": 0.44}
        if (folder / "config.json").exists():
            self.config |= json.loads((folder / "config.json").read_text(encoding="utf-8"))
        self.threshold = float(self.config["threshold"])
        self.tokenizer = Tokenizer.from_file(str(folder / "tokenizer.json"))
        self.tokenizer.enable_truncation(MAX_TOKENS)
        self.tokenizer.no_padding()
        options = ort.SessionOptions()
        options.intra_op_num_threads = 1
        # Short bursts, so a memory arena would keep the largest batch forever.
        options.enable_cpu_mem_arena = False
        self.session = ort.InferenceSession(str(folder / "model.onnx"), options, providers=["CPUExecutionProvider"])
        self.inputs = {i.name for i in self.session.get_inputs()}
        self.cache: dict[str, np.ndarray] = {}

    def _run(self, text: str) -> np.ndarray:
        row = self.tokenizer.encode(text)
        ids = np.array([row.ids], dtype=np.int64)
        mask = np.array([row.attention_mask], dtype=np.int64)
        feed = {"input_ids": ids, "attention_mask": mask}
        if "token_type_ids" in self.inputs:
            feed["token_type_ids"] = np.zeros_like(ids)
        hidden = self.session.run(None, feed)[0]
        if self.config["pooling"] == "cls":
            out = hidden[:, 0]
        else:
            out = (hidden * mask[..., None]).sum(1) / mask.sum(1, keepdims=True)
        return (out / np.linalg.norm(out, axis=1, keepdims=True))[0]

    def vectors(self, texts: list[str]) -> np.ndarray:
        new = list(dict.fromkeys(t for t in texts if t not in self.cache))
        if len(self.cache) + len(new) > _CACHE_LIMIT:
            self.cache.clear()
        # Encode one at a time, because int8 results shift with whatever shares the batch.
        for text in new:
            self.cache[text] = self._run(text)
        return np.stack([self.cache[t] for t in texts])


@lru_cache(maxsize=1)
def _load() -> Encoder:
    return Encoder(MODEL_DIR)


def encoder() -> Encoder | None:
    """None when the setting is off or the model files are missing, so the rules work alone."""
    if not get_settings().skill_close_match or not (MODEL_DIR / "model.onnx").exists():
        return None
    return _load()


def credit() -> float:
    return get_settings().skill_close_match_credit


def _parts(line: str) -> list[str]:
    if ":" in line and len(line.split(":", 1)[0].split()) <= 3:
        # Keep the list after a label, like "Tools: Excel, Canva".
        line = line.split(":", 1)[1]
    items = [p.strip() for p in line.split(",")]
    if len(items) > 1 and all(0 < len(p.split()) <= 4 for p in items):
        # Treat short comma parts as a list of skills.
        return items
    return [s.strip() for s in _SENTENCE.split(line)]


def neutral(text: str) -> str:
    """Same words whoever wrote it: no name placeholders, no gendered pronouns or titles."""
    text = _PLACEHOLDER.sub(" ", text)
    text = _GENDER_WORD.sub(lambda m: _GENDERED[m.group(1).lower()], text)
    return re.sub(r"\s+", " ", text).strip(" .;,")


def snippets(profile, markdown: str) -> list[tuple[str, str]]:
    """(where, text) for every resume line worth comparing: job highlights, resume lines, listed skills."""
    found = [(job.organisation or job.title, line) for job in profile.experience for line in job.highlights]
    section = "Resume"
    for raw in markdown.split("\n"):
        line = raw.strip()
        if line.startswith("#"):
            section = line.lstrip("#").strip() or section
            continue
        found += [(section, part) for part in _parts(line.lstrip("-*•· ").strip())]
    found += [("Skills", s) for s in profile.skills]
    seen, out = set(), []
    for where, text in found:
        text = neutral(text)
        key = text.lower()
        if not text or key in seen:
            continue
        seen.add(key)
        out.append((where, text[:300]))
    return out[:MAX_SNIPPETS]


def guarded(skill: str) -> bool:
    """Names like C, R, Go, C# and C++ are matched by their exact spelling only; a model blurs them."""
    key = skill_key(skill)
    return len(key) <= 2 or "+" in key or "#" in key


def _texts(skill: str) -> list[str]:
    return [skill] + ([note(skill)] if note(skill) else [])


def _bare(word: str) -> str:
    return re.sub(r"[^a-z0-9]", "", word)


def without_shared_words(text: str, skill: str) -> str | None:
    """The line with words that share a stem with the skill name hidden ("Dock operations" for Docker)."""
    names = {_bare(w) for w in re.findall(TOKEN, skill.lower())} - {""}

    def shared(word):
        b = _bare(word)
        return b and any(b == n or (min(len(b), len(n)) >= 3 and (n.startswith(b) or b.startswith(n))) for n in names)

    words = text.split()
    kept = [w for w in words if not any(shared(t) for t in re.findall(TOKEN, w.lower()))]
    return None if len(kept) == len(words) else " ".join(kept) or "."


@lru_cache(maxsize=512)
def _rivals(skill: str) -> tuple[str, ...]:
    """The other common skills a line could be about; names that share a wording with this one are left out."""
    own = skill_aliases(skill)
    return tuple(k for k in NOTES if not skill_aliases(k) & own)


def judge(enc, skill: str, lines: list[str]) -> tuple[int, float] | None:
    """(line index, similarity) of the best line that passes every check, else None."""
    if guarded(skill) or not lines:
        return None
    # 1. Compare the skill with every line
    mine = enc.vectors(_texts(skill))
    vecs = enc.vectors(lines)
    sims = (vecs @ mine.T).max(1)
    rivals = [enc.vectors(_texts(k)) for k in _rivals(skill)]
    # 2. Try lines from best to worst
    for j in np.argsort(-sims):
        sim = float(sims[j])
        if sim < enc.threshold:
            break
        # 3. Skip lines that fit another skill clearly better
        best_rival = max(((r @ vecs[j]).max() for r in rivals), default=0.0)
        if sim < best_rival - MARGIN:
            continue
        # 4. Skip lines that rely on words shared with the skill name
        hidden = without_shared_words(lines[j], skill)
        if hidden and float((enc.vectors([hidden]) @ mine.T).max()) < enc.threshold - SHARED_DROP:
            continue
        return int(j), sim
    return None


def close_matches(skills: list[str], profile, markdown: str) -> dict[str, dict]:
    """Best resume line for each skill when it is close enough; the recruiter judges it."""
    enc = encoder()
    if enc is None or not skills:
        return {}
    lines = snippets(profile, markdown)
    out = {}
    for name in skills:
        found = judge(enc, name, [t for _, t in lines])
        if found:
            j, sim = found
            out[name] = {"where": lines[j][0], "text": lines[j][1], "similarity": round(sim, 2)}
    return out
