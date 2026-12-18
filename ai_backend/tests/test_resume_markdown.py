import pytest

from app.llm.redact import redact_personal_info
from app.services.resume_markdown import is_heading, to_markdown, without_personal_details

RESUME = """MICHELLE YI
Professional Clerk
+60 12 3456 7890 • mich.yi@example.com • linkedin.com/in/michelle
No. 12, Jalan Merdeka, 75000 Melaka

EXECUTIVE SUMMARY
• Professional Clerk with 10 years of experience

PROFESSIONAL EXPERIENCE
PERSONAL ASSISTANT
Feb 2007 - Aug 2010
• Supported the Sales Director

Personal Details
Date of Birth: 1 January 1990
Religion: Islam

REFERENCES
Dr. Tan, 012-111 2222
"""


def test_headings_and_bullets_become_markdown():
    md = to_markdown(RESUME)
    assert "## Executive Summary" in md and "## Professional Experience" in md
    assert "- Professional Clerk with 10 years of experience" in md


def test_sentences_and_job_titles_are_not_headings():
    assert not is_heading("Experienced machine learning")
    assert not is_heading("business objectives.")
    assert not is_heading("PERSONAL ASSISTANT")
    assert is_heading("WORK EXPERIENCE") and is_heading("Key Skills")


def test_personal_details_are_removed_but_work_stays():
    clean = without_personal_details(to_markdown(RESUME))
    for private in ("MICHELLE YI", "3456 7890", "mich.yi@example.com", "linkedin", "Jalan Merdeka", "1990", "Islam", "Dr. Tan"):
        assert private not in clean
    assert "PERSONAL ASSISTANT" in clean and "Feb 2007 - Aug 2010" in clean
    assert "Professional Clerk" in clean


def test_names_with_qualifications_and_year_ranges():
    clean = without_personal_details(to_markdown("JOHN SIM, CA\nSenior Accountant\n\nEDUCATION\nBachelor of Accounting\n2012 - 2016"))
    assert "JOHN SIM" not in clean
    # A year range is not a phone number.
    assert "2012 - 2016" in clean


def test_ocr_slips_are_cleaned():
    md = to_markdown("。SKILLS。\nAl / ML Technology\nNatural Language Processing\n(NLP)\no\nAl-Azhar University")
    assert "## Skills" in md
    assert "AI / ML Technology" in md and "Natural Language Processing (NLP)" in md
    # A name starting with "Al-" is left alone.
    assert "\no\n" not in md and "Al-Azhar" in md


def test_details_section_and_home_city_are_removed():
    text = "JAKE WYATT\nAthens, GA\n\n。DETAILS。\nAthens, GA\n\nPROFILE\nAI engineer.\n\nEXPERIENCE\nEngineer at Siemens, Alpharetta, GA"
    clean = without_personal_details(to_markdown(text))
    assert "Athens" not in clean
    # A workplace is not personal data.
    assert "Siemens, Alpharetta, GA" in clean


def test_invisible_characters_do_not_hide_the_name():
    clean = without_personal_details(to_markdown("Daniel Lim Wei​\nProduct Engineer\n​\nㅡ​\n\nSKILLS\nHTML"))
    assert "Daniel" not in clean and "​" not in clean and "ㅡ" not in clean
    assert "Product Engineer" in clean and "HTML" in clean


# Check referee sections
@pytest.mark.parametrize("heading", ["REFERENCE", "References", "REFEREE", "Referees"])
def test_singular_and_plural_reference_headings_count(heading):
    assert is_heading(heading)


def test_referees_are_removed_from_the_research_cleaner():
    text = "RESUME\nAina Example\nSoftware Engineer\n\nEXPERIENCE\nBuilt APIs\n\nREFERENCE\nDania Example\nManager, 012-345 6789"
    out = redact_personal_info(text)
    assert "Dania" not in out and "012" not in out and "Built APIs" in out


def test_a_skill_that_mentions_reference_stays():
    out = redact_personal_info("RESUME\nAina Example\n\nSKILLS\nCross-reference checks, SQL")
    assert "Cross-reference checks" in out


@pytest.mark.parametrize("text", [
    "RESUME\nAina Example\n\nSKILLS\nPython\nReference Data Management\nSQL\nExcel\n\nEXPERIENCE\nBuilt APIs",
    "RESUME\nAina Example\n\nSKILLS\nCross-reference Checks\nSQL\nExcel",
    "RESUME\nAina Example\n\nReference Data Skills\nSQL\nExcel",
    "RESUME\nAina Example\n\nSUMMARY\nProvided reference letters for interns. SQL and Excel daily.",
])
def test_reference_words_inside_skills_keep_the_text(text):
    out = redact_personal_info(text)
    assert "SQL" in out and "Excel" in out


@pytest.mark.parametrize("heading", ["Reference Data Management", "Cross-reference Checks"])
def test_skill_lines_with_reference_are_not_headings(heading):
    assert not is_heading(heading)
