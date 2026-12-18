from enum import StrEnum


class RejectionReason(StrEnum):
    SKILLS = "skills"
    EXPERIENCE = "experience"
    AVAILABILITY = "availability"
    ROLE_CLOSED = "role_closed"
    OTHER_CANDIDATE = "other_candidate"
    MISSING_CERTIFICATE = "missing_certificate"


ADVICE = {
    "skills": "Try adding a short project example that shows the skills requested in the job. Your experience is worth making visible.",
    "experience": "This role needed different experience. Consider a nearby role and show what you have learned through work, study or projects.",
    "availability": "The timing or work arrangements did not line up. Check these details early in your next application to find a better fit.",
    "role_closed": "This role is no longer available. Keep your resume ready and look for similar openings when you feel ready.",
    "other_candidate": "Another applicant was chosen for this role. This does not define your abilities. Keep the examples you are proud of for your next application.",
    "missing_certificate": "A certificate this role asks for was not shown. If you hold it, add it to your resume or profile. If not, look for roles that do not need it or plan to earn it.",
}
