"""Task #71 - skill extraction from a job description.

Method A: exact matching (word-boundary match against a standard skill list).
Method B: exact matching + fuzzy matching (rapidfuzz) for typos and odd spellings.

The standard skill list is built from ai_backend/data/catalog/roles.json
(158 roles) plus a short hand-written list of skills the catalogue lacks
(EXTRA_SKILLS) plus spelling variants (SKILL_ALIASES).
"""
import json
import re
import warnings
from collections import Counter
from functools import lru_cache
from pathlib import Path

try:
    from rapidfuzz import fuzz

    def _ratio(a: str, b: str) -> float:
        return fuzz.ratio(a, b)

except ImportError:  # keeps the file runnable without rapidfuzz (pip install rapidfuzz)
    from difflib import SequenceMatcher

    def _ratio(a: str, b: str) -> float:
        return 100 * SequenceMatcher(None, a, b).ratio()

# roles.json keeps skills as role["skills"][section] = [{"name": ...}, ...] or ["name", ...]
CATALOG_SECTIONS = ("market_core", "market_common", "tools", "soft", "optional", "llm_drafted")

# Skills the job descriptions use but roles.json does not list.
EXTRA_SKILLS: list[str] = [
    "Flutter", "Dart", "REST API", "Firebase", "FastAPI", "Scikit-learn", "SwiftUI",
    "Vue.js", "Laravel", "Requirements Analysis", "Technical Writing", "Markdown",
    "TCP/IP", "Networking", "Windows", "PowerShell", "Copywriting", "Canva",
    "Google Analytics", "Blender", "Unity", "Selenium", "Kotlin", "Swift", "Android",
    "iOS", "C", "C++", "C#", "PHP", "Terraform", "Airflow", "NLP", "Network Security",
]

# spelling variant (lower case) -> standard name
SKILL_ALIASES: dict[str, str] = {
    "powerbi": "Power BI", "power-bi": "Power BI", "ms power bi": "Power BI",
    "microsoft power bi": "Power BI",
    "ms excel": "Excel", "microsoft excel": "Excel", "ms-excel": "Excel",
    "rest apis": "REST API", "restful api": "REST API", "restful apis": "REST API",
    "rest api's": "REST API",
    "reactjs": "React", "react.js": "React", "react js": "React",
    "nodejs": "Node.js", "node js": "Node.js",
    "vuejs": "Vue.js", "vue js": "Vue.js", "vue.js": "Vue.js",
    "scikit learn": "Scikit-learn", "sklearn": "Scikit-learn", "scikit-learn": "Scikit-learn",
    "cicd": "CI/CD", "ci cd": "CI/CD", "ci-cd": "CI/CD",
    "ui ux": "UI/UX", "ux/ui": "UI/UX", "ui and ux": "UI/UX",
    "c sharp": "C#", "csharp": "C#", "c plus plus": "C++", "cpp": "C++",
    "postgres": "PostgreSQL", "postgre sql": "PostgreSQL",
    "mongo db": "MongoDB", "k8s": "Kubernetes",
    "amazon web services": "AWS", "amazon web services aws": "AWS",
    "type script": "TypeScript", "java script": "JavaScript",
    "swift ui": "SwiftUI", "spring-boot": "Spring Boot", "springboot": "Spring Boot",
    "fast api": "FastAPI", "tcp ip": "TCP/IP",
    "natural language processing": "NLP", "pyspark": "Apache Spark",
}

NICE_TO_HAVE_CUES = re.compile(
    r"\b(preferred|preferably|a plus|an advantage|advantageous|advantage|bonus|"
    r"good to have|nice to have|optional|desirable|an asset|beneficial|ideally)\b",
    re.IGNORECASE,
)

# generic words that appear in roles.json as "skills" but say nothing on their own
_STOP = {"frameworks", "tools", "software", "technology", "skills", "management", "analysis",
         "engineering", "design", "sales", "support", "training", "mobile", "cloud", "servers",
         "server", "network", "networks", "database", "databases", "analyze", "analytics",
         "infrastructure", "deployment", "modeling", "modelling", "automation", "interfaces",
         "queries", "scripting", "tuning", "assessments", "classification", "resource",
         "statistical", "cleaning", "firmware", "prototypes", "roadmaps", "backup", "power",
         "ms", "bi", "api", "apis", "rest", "web", "data", "security", "google", "spring"}
MIN_ROLES = 2  # a name must appear in at least this many roles (or be hand-added)


def _is_good_name(name: str) -> bool:
    n = name.strip()
    words = n.split()
    return (2 <= len(n) <= 40 and len(words) <= 3 and any(c.isalpha() for c in n)
            and n.lower() not in _STOP)


def find_roles_json() -> Path | None:
    for parent in Path(__file__).resolve().parents:
        p = parent / "ai_backend" / "data" / "catalog" / "roles.json"
        if p.exists():
            return p
    return None


@lru_cache(maxsize=1)
def load_catalog(roles_path: str | None = None) -> dict[str, str]:
    """Return {lower-case spelling: standard name}."""
    counts: Counter = Counter()  # lower-case name -> number of times listed in roles.json
    casing: dict[str, Counter] = {}
    path = Path(roles_path) if roles_path else find_roles_json()
    if path and path.exists():
        data = json.loads(path.read_text(encoding="utf-8"))
        for role in data.get("roles", []):
            sk = role.get("skills", {})
            for section in CATALOG_SECTIONS:
                for item in sk.get(section, []):
                    name = item.get("name") if isinstance(item, dict) else item
                    if isinstance(name, str) and _is_good_name(name):
                        key = name.strip().lower()
                        counts[key] += 1
                        casing.setdefault(key, Counter())[name.strip()] += 1
        counts = Counter({n: c for n, c in counts.items() if c >= MIN_ROLES})
    else:
        warnings.warn("roles.json not found - using only EXTRA_SKILLS and aliases")

    best: dict[str, str] = {}  # lower -> most common casing
    for key in counts:
        best[key] = casing[key].most_common(1)[0][0]
    for name in EXTRA_SKILLS:
        best[name.lower()] = name
    for alias, std in SKILL_ALIASES.items():
        best[alias] = std
        best.setdefault(std.lower(), std)
    return best


def canonicalize(name: str, catalog: dict[str, str] | None = None) -> str:
    cat = catalog if catalog is not None else load_catalog()
    clean = re.sub(r"\s+", " ", name.strip())
    return cat.get(clean.lower(), clean)


def split_clauses(text: str) -> list[str]:
    parts = re.split(r"(?<=[.!?;])\s+|[\n\r\u2022]+|,?\s+but\s+", str(text))
    return [p.strip() for p in parts if p and p.strip()]


def is_nice_to_have(clause: str) -> bool:
    return NICE_TO_HAVE_CUES.search(clause) is not None


def _pattern(key: str) -> re.Pattern:
    if len(key) <= 1:  # "c": only the capital letter on its own, not "C-suite" or "Vitamin C"
        return re.compile(rf"(?<![A-Za-z0-9+#\-]){re.escape(key.upper())}(?![A-Za-z0-9+#\-])")
    return re.compile(rf"(?<![a-z0-9+#]){re.escape(key)}(?![a-z0-9+#])")


@lru_cache(maxsize=1)
def _patterns() -> list[tuple[re.Pattern, str, bool]]:
    return [(_pattern(k), v, len(k) <= 1) for k, v in load_catalog().items()]


@lru_cache(maxsize=1)
def _fuzzy_index() -> dict[tuple[int, str], list[tuple[str, str]]]:
    idx: dict[tuple[int, str], list[tuple[str, str]]] = {}
    for key, std in load_catalog().items():
        if len(key) >= 6 and re.fullmatch(r"[a-z0-9+#./ -]+", key):
            idx.setdefault((len(key.split()), key[0]), []).append((key, std))
    return idx


def _drop_inner(spans: list[tuple[int, int, str]]) -> set[str]:
    """Longest match wins: 'Spring Boot' beats 'Spring', 'Power BI' beats 'BI'."""
    keep = set()
    for s, e, std in spans:
        if not any(s2 <= s and e <= e2 and (e2 - s2) > (e - s) for s2, e2, _ in spans):
            keep.add(std)
    return keep


def _exact_hits(clause: str) -> set[str]:
    low = clause.lower()
    spans = []
    for pat, std, case_sensitive in _patterns():
        for m in pat.finditer(clause if case_sensitive else low):
            spans.append((m.start(), m.end(), std))
    return _drop_inner(spans)


def _fuzzy_hits(clause: str, threshold: float) -> set[str]:
    words = re.findall(r"[a-z0-9+#./-]+", clause.lower())
    hits = set()
    index = _fuzzy_index()
    for n in (1, 2, 3):
        for i in range(len(words) - n + 1):
            gram = " ".join(words[i:i + n])
            if len(gram) < 6:
                continue
            for key, std in index.get((n, gram[0]), []):
                if abs(len(key) - len(gram)) <= 2 and _ratio(gram, key) >= threshold:
                    hits.add(std)
    return hits


def _extract(text: str, fuzzy: bool, threshold: float) -> dict[str, list[str]]:
    required: set[str] = set()
    nice: set[str] = set()
    for clause in split_clauses(text):
        found = _exact_hits(clause)
        if fuzzy:
            found |= _fuzzy_hits(clause, threshold)
        (nice if is_nice_to_have(clause) else required).update(found)
    nice -= required  # required wins if a skill shows up in both places
    return {"required": sorted(required), "nice_to_have": sorted(nice)}


def extract_exact(text: str) -> dict[str, list[str]]:
    """Method A."""
    return _extract(text, fuzzy=False, threshold=0)


def extract_fuzzy(text: str, threshold: float = 88) -> dict[str, list[str]]:
    """Method B: exact matching plus rapidfuzz matching."""
    return _extract(text, fuzzy=True, threshold=threshold)


if __name__ == "__main__":
    demo = "We need Python, PowerBI and SQL. Knowledge of Tableau is a plus."
    print(extract_exact(demo))
    print(extract_fuzzy(demo))