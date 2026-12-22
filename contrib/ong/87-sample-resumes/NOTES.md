# Notes — Task #87 (Two Fictional Sample Resumes)

## What I made
- Created **two print-ready, 1-page A4 fictional resumes** in `contrib/ong/87-sample-resumes/` for testing and for judges to scan at the Showcase table.
- **Resume 1 — Strong (`sample_01_strong_software_engineer_A4.pdf`)**: Strong Junior Software Engineer resume with a formal headshot (Amirul Hakim bin Roslan) — CGPA 3.72/4.00, FastAPI backend internship with quantified results (8 REST API endpoints, ~30% less manual work), 3 technical projects, cloud certification, and hackathon finalist experience.
- **Resume 2 — Weaker (`sample_02_weak_customer_support_A4.pdf`)**: Weaker Customer Support Assistant resume with a casual headshot (Mohammad Hafiz bin Salleh) — CGPA 2.42/4.00, generic summary, and short-term cashier/temporary clerk duties with no quantified achievements or relevant certifications.
- Kept both PDFs crisp with clear dark text, light backgrounds, and real selectable text (not scanned images) so both phone cameras and `pdfplumber` parsers can read them easily.

## Safety and data notes
- All names, phone numbers, emails (`@example.com`), companies, schools, and AI-generated headshots are **100% fake (zero real PII)**.
- Each page includes a small footer note marking it as a fictional sample for Showcase and testing only.
- Existing benchmark resumes from Task `#62` remain inside `contrib/ong/synthetic_resumes/`.

## What to test next
- Print both PDFs at **100% scale on A4 paper** (do not shrink margins unevenly) and test scanning them with a phone camera on the Showcase desk.
- Upload both PDFs to CareerBridgeAI (including the `#62` Resume X-ray tool) to confirm how the system scores and compares a strong vs. weaker resume before Showcase day.