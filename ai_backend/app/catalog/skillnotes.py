"""One-line meanings of common catalogue skills, so a close match compares a resume line with what the skill is."""

from functools import lru_cache

from app.catalog.skillnames import skill_aliases, skill_key

NOTES = {
    # Programming and data
    "python": "Python programming: scripts, data work with pandas and NumPy, web apps with Django or Flask",
    "java": "Java programming: object-oriented code, Spring Boot services and Android apps",
    "javascript": "JavaScript programming for interactive web pages, Node.js, React and other web frameworks",
    "c++": "C++ programming with classes, pointers and the standard template library",
    "c#": "C# programming on .NET, ASP.NET and Unity",
    "c": "C programming language for embedded systems and microcontrollers",
    "php": "PHP web programming with Laravel or WordPress",
    "r": "R programming language for statistics in RStudio with tidyverse and ggplot2",
    "go": "Go programming language (Golang) for backend services",
    "sql": "SQL database queries, joins, tables and stored procedures in MySQL, PostgreSQL or SQL Server",
    "html": "HTML markup for the structure of web pages",
    "css": "CSS styling and layout of web pages",
    "bash": "Bash shell scripting on Linux",
    "backend development": "Backend development: building server-side APIs, business logic and databases for apps",
    "machine learning": "Machine learning: training predictive models such as classifiers, regression and neural networks",
    "data analysis": "Data analysis: cleaning data, finding trends and patterns and reporting insights",
    "statistics": "Statistics: hypothesis tests, regression and statistical analysis of data",
    "quality assurance": "Quality assurance: testing products or software against standards, finding and logging defects",
    "user experience design": "User experience design: user research, wireframes, prototypes and usability testing",
    # Tools and platforms
    "git": "Git version control: commits, branches and pull requests on GitHub or GitLab",
    "docker": "Docker software containers: packaging applications into container images and running them",
    "kubernetes": "Kubernetes orchestration of software containers in clusters",
    "linux": "Linux operating system administration: Ubuntu or CentOS servers and shell commands",
    "amazon web services aws": "Amazon Web Services cloud computing: EC2, S3, Lambda and other AWS services",
    "microsoft azure": "Microsoft Azure cloud computing services",
    "computer networking": "Computer networking: routers, switches, LAN, Wi-Fi and network configuration",
    "technical support": "Technical support: helpdesk, fixing computer, printer and software problems for users",
    "atlassian jira": "Jira issue tracking for software project tasks",
    "tableau": "Tableau data visualisation dashboards",
    "microsoft power bi": "Power BI business intelligence dashboards and reports",
    "salesforce": "Salesforce CRM platform administration and reports",
    "autodesk autocad": "AutoCAD computer-aided design for technical drawings",
    "autodesk revit": "Revit building information modelling for architecture",
    # Office and design
    "microsoft office": "Microsoft Office suite: Word, Excel, PowerPoint and Outlook",
    "microsoft excel": "Microsoft Excel spreadsheets with formulas, pivot tables and charts",
    "microsoft word": "Microsoft Word word processing for documents, reports and letters",
    "microsoft powerpoint": "Microsoft PowerPoint presentation slides",
    "microsoft outlook": "Microsoft Outlook email and calendar",
    "adobe photoshop": "Adobe Photoshop photo editing and image retouching",
    "adobe illustrator": "Adobe Illustrator vector graphics and illustrations",
    "canva": "Canva for designing social media graphics, posters and presentations",
    "graphic design": "Graphic design: visual design of posters, logos, banners and brand graphics",
    "video editing": "Video editing: cutting and editing video footage with editing software",
    # Business, finance and people
    "accounting": "Accounting: bookkeeping, journal entries, ledgers and financial statements",
    "audit": "Audit: examining financial records and internal controls",
    "financial reporting": "Financial reporting: preparing financial statements and management accounts",
    "payroll": "Payroll: calculating and paying employee salaries, wages and statutory deductions",
    "recruiting": "Recruiting: sourcing, screening and interviewing job candidates",
    "project management": "Project management: planning scope, schedule, budget and team tasks to deliver a project",
    "inventory management": "Inventory management: tracking stock levels, stock counts and reordering",
    "sales": "Sales: selling products to customers and closing deals",
    "customer service": "Customer service: helping customers, answering enquiries and handling complaints",
    "event management": "Event management: planning and running events, venues, vendors and schedules",
    # Marketing and writing
    "social media marketing": "Social media marketing: managing brand accounts, posts and ads on Instagram, Facebook or TikTok",
    "search engine optimization": "Search engine optimization: improving website ranking on Google search",
    "content writing": "Content writing: writing articles, blog posts and web copy",
    "public speaking": "Public speaking: presenting and speaking to an audience",
    # Service, health and teaching
    "food safety": "Food safety: hygiene and safe handling of food in kitchens",
    "patient care": "Patient care: looking after patients, nursing and monitoring their health",
    "lesson planning": "Lesson planning: preparing lessons, teaching materials and activities for students",
    "malay language": "Malay language (Bahasa Melayu) speaking and writing",
}


@lru_cache(maxsize=2048)
def note(name: str) -> str | None:
    """The meaning of a skill, also found by another wording ("Structured query language SQL" -> SQL)."""
    key = skill_key(name)
    if key in NOTES:
        return NOTES[key]
    found = next((a for a in sorted(skill_aliases(name)) if a in NOTES), None)
    # Also match short names, like "Excel"
    found = found or next((k for k in NOTES if key in skill_aliases(k)), None)
    return NOTES.get(found)
