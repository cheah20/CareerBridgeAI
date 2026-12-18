import re
from collections import Counter
from functools import lru_cache

from app.matching.roles import load_roles

SECTIONS = ("market_core", "market_common", "tools", "soft", "optional", "llm_drafted")
# A catalogue name must appear in at least this many roles to be kept.
MIN_ROLES = 2

# Skills seen in job ads that roles.json does not list.
EXTRA = [
    "Flutter", "Dart", "REST API", "Firebase", "FastAPI", "Scikit-learn", "SwiftUI", "Vue.js", "Laravel",
    "Requirements Analysis", "Technical Writing", "Markdown", "TCP/IP", "Networking", "Windows", "PowerShell",
    "Copywriting", "Canva", "Google Analytics", "Blender", "Unity", "Selenium", "Kotlin", "Swift", "Android",
    "iOS", "C", "C++", "C#", "PHP", "Terraform", "Airflow", "NLP", "Network Security",
]

# Map lowercase spellings and variants to one standard skill name.
ALIASES = {
    "powerbi": "Power BI", "power-bi": "Power BI", "ms power bi": "Power BI", "microsoft power bi": "Power BI",
    "ms excel": "Excel", "microsoft excel": "Excel", "ms-excel": "Excel",
    "rest apis": "REST API", "restful api": "REST API", "restful apis": "REST API", "rest api's": "REST API",
    "reactjs": "React", "react.js": "React", "react js": "React",
    "nodejs": "Node.js", "node js": "Node.js",
    "vuejs": "Vue.js", "vue js": "Vue.js", "vue.js": "Vue.js",
    "scikit learn": "Scikit-learn", "sklearn": "Scikit-learn", "scikit-learn": "Scikit-learn",
    "cicd": "CI/CD", "ci cd": "CI/CD", "ci-cd": "CI/CD",
    "ui ux": "UI/UX", "ux/ui": "UI/UX", "ui and ux": "UI/UX",
    "c sharp": "C#", "csharp": "C#", "c plus plus": "C++", "cpp": "C++",
    "postgres": "PostgreSQL", "postgre sql": "PostgreSQL", "mongo db": "MongoDB", "k8s": "Kubernetes",
    "amazon web services": "AWS", "amazon web services aws": "AWS",
    "type script": "TypeScript", "java script": "JavaScript",
    "swift ui": "SwiftUI", "spring-boot": "Spring Boot", "springboot": "Spring Boot",
    "fast api": "FastAPI", "tcp ip": "TCP/IP", "natural language processing": "NLP", "pyspark": "Apache Spark",
}

NICE = re.compile(
    r"\b(preferred|preferably|a plus|an advantage|advantageous|advantage|bonus|good to have|nice to have|"
    r"optional|desirable|an asset|beneficial|ideally)\b",
    re.IGNORECASE,
)

# Generic words that roles.json lists as skills but mean nothing alone.
STOP = {
    "frameworks", "tools", "software", "technology", "skills", "management", "analysis", "engineering", "design",
    "sales", "support", "training", "mobile", "cloud", "servers", "server", "network", "networks", "database",
    "databases", "analyze", "analytics", "infrastructure", "deployment", "modeling", "modelling", "automation",
    "interfaces", "queries", "scripting", "tuning", "assessments", "classification", "resource", "statistical",
    "cleaning", "firmware", "prototypes", "roadmaps", "backup", "power", "ms", "bi", "api", "apis", "rest", "web",
    "data", "security", "google", "spring",
}


def extract(text: str) -> dict[str, list[str]]:
    required: set[str] = set()
    nice: set[str] = set()
    for clause in _clauses(text):
        (nice if NICE.search(clause) else required).update(_hits(clause))
    return {"required": sorted(required), "nice_to_have": sorted(nice - required)}


def names_in(text: str) -> set[str]:
    found = extract(text)
    return {*found["required"], *found["nice_to_have"]}


def canonical(name: str) -> str:
    clean = re.sub(r"\s+", " ", name.strip())
    return _catalog().get(clean.lower(), clean)


def catalog() -> dict:
    entries = _catalog()
    names = sorted({std for std in entries.values()}, key=str.lower)
    aliases = {key: std for key, std in entries.items() if key != std.lower()}
    return {"names": names, "aliases": aliases}


def _clauses(text: str) -> list[str]:
    parts = re.split(r"(?<=[.!?;])\s+|[\n\r\u2022]+|,?\s+but\s+", text)
    return [p.strip() for p in parts if p.strip()]


def _good(name: str) -> bool:
    n = name.strip()
    return 2 <= len(n) <= 40 and len(n.split()) <= 3 and any(c.isalpha() for c in n) and n.lower() not in STOP


@lru_cache(maxsize=1)
def _catalog() -> dict[str, str]:
    counts: Counter = Counter()
    casing: dict[str, Counter] = {}
    for role in load_roles():
        for section in SECTIONS:
            for item in role.get("skills", {}).get(section, []):
                name = item.get("name") if isinstance(item, dict) else item
                if isinstance(name, str) and _good(name):
                    key = name.strip().lower()
                    counts[key] += 1
                    casing.setdefault(key, Counter())[name.strip()] += 1
    # Keep names that appear in enough roles and use their most common casing.
    out = {key: casing[key].most_common(1)[0][0] for key, n in counts.items() if n >= MIN_ROLES}
    out.update({name.lower(): name for name in EXTRA})
    for alias, std in ALIASES.items():
        out[alias] = std
        out.setdefault(std.lower(), std)
    return out


def _pattern(key: str) -> re.Pattern:
    # A single letter like "C" must stand alone as a capital, not in "C-suite" or "Vitamin C".
    if len(key) <= 1:
        return re.compile(rf"(?<![A-Za-z0-9+#\-]){re.escape(key.upper())}(?![A-Za-z0-9+#\-])")
    return re.compile(rf"(?<![a-z0-9+#]){re.escape(key)}(?![a-z0-9+#])")


@lru_cache(maxsize=1)
def _patterns() -> list[tuple[re.Pattern, str, bool]]:
    return [(_pattern(key), std, len(key) <= 1) for key, std in _catalog().items()]


def _hits(clause: str) -> set[str]:
    low = clause.lower()
    spans = [(m.start(), m.end(), std) for pat, std, exact_case in _patterns()
             for m in pat.finditer(clause if exact_case else low)]
    # The longest match wins, so "Spring Boot" beats "Spring".
    return {std for s, e, std in spans
            if not any(s2 <= s and e <= e2 and e2 - s2 > e - s for s2, e2, _ in spans)}
