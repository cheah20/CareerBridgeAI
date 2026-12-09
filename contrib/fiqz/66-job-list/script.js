// Example 1: tabs. Buttons with data-tab show the matching <section data-panel>.
document.querySelectorAll(".tabs button").forEach((button) => {
  button.addEventListener("click", () => {
    document.querySelectorAll(".tabs button").forEach((b) => b.classList.toggle("active", b === button));
    document.querySelectorAll("[data-panel]").forEach((p) => (p.hidden = p.dataset.panel !== button.dataset.tab));
  });
});

// Example 2: a button that shows a message instead of saving.
document.querySelectorAll("[data-demo]").forEach((button) => {
  button.addEventListener("click", () => {
    document.getElementById("message").textContent = button.dataset.demo;
  });
});

// ---- Your own code below this line ----
const JOBS = [
{
  id: "JOB-101",
  title: "Junior Mobile App Developer",
  company: "Zenith Global Solutions Sdn Bhd",
  location: "Kuala Lumpur",
  salaryMin: 3500,
  salaryText: "RM 3,500 – RM 4,800",
  workType: "Full-time",
  workMode: "Hybrid",
  experience: "Junior",
  industry: "Information Technology",
  match: 94,
  level: "Strong Match",
  badgeClass: "ok",
  skills: ["Flutter", "Dart", "REST API", "Git", "Firebase"],
  posted: "2 days ago"
},
{
  id: "JOB-102",
  title: "Frontend Flutter Engineer",
  company: "Bayu Digital Pay Sdn Bhd",
  location: "Selangor",
  salaryMin: 4200,
  salaryText: "RM 4,200 – RM 5,500",
  workType: "Full-time",
  workMode: "Hybrid",
  experience: "Junior",
  industry: "FinTech",
  match: 88,
  level: "Strong Match",
  badgeClass: "ok",
  skills: ["Flutter", "Dart", "UI/UX", "State Management"],
  posted: "3 days ago"
},
{
  id: "JOB-103",
  title: "Mobile Software Engineer (Cross-Platform)",
  company: "Kulai Tech Logistics Sdn Bhd",
  location: "Johor Bahru",
  salaryMin: 4800,
  salaryText: "RM 4,800 – RM 6,200",
  workType: "Full-time",
  workMode: "On-site",
  experience: "Mid-Level",
  industry: "E-Commerce",
  match: 79,
  level: "Moderate Match",
  badgeClass: "warn",
  skills: ["Flutter", "REST API", "SQLite", "Docker"],
  posted: "5 days ago"
},
{
  id: "JOB-104",
  title: "Software Engineering Intern (Mobile)",
  company: "Awan Cloud Systems Sdn Bhd",
  location: "Penang",
  salaryMin: 1200,
  salaryText: "RM 1,200 – RM 1,500",
  workType: "Internship",
  workMode: "Remote",
  experience: "Fresh Graduate",
  industry: "Information Technology",
  match: 74,
  level: "Moderate Match",
  badgeClass: "warn",
  skills: ["Dart", "Git", "HTML/CSS"],
  posted: "1 week ago"
},
{
  id: "JOB-105",
  title: "Backend Python & API Developer",
  company: "Nexus Telco Innovations Sdn Bhd",
  location: "Kuala Lumpur",
  salaryMin: 5000,
  salaryText: "RM 5,000 – RM 6,800",
  workType: "Contract",
  workMode: "Hybrid",
  experience: "Mid-Level",
  industry: "Telecommunications",
  match: 61,
  level: "Fair Match",
  badgeClass: "warn",
  skills: ["Python", "FastAPI", "PostgreSQL", "REST API"],
  posted: "1 week ago"
}
];

const container = document.getElementById("jobListContainer");
const resultCount = document.getElementById("resultCount");

function renderJobs(list) {
// Always sort by AI match % descending
const sorted = [...list].sort((a, b) => b.match - a.match);
resultCount.textContent = `Showing ${sorted.length} open job${sorted.length === 1 ? "" : "s"}`;

if (sorted.length === 0) {
  container.innerHTML = `
    <div style="padding:28px; text-align:center; border:1px dashed var(--line); border-radius:10px;">
      <p style="margin:0 0 6px 0; font-weight:600;">No jobs match your current filters</p>
      <p class="muted" style="margin:0; font-size:13px;">Try clearing Location, Salary, or Industry filters to broaden your results.</p>
    </div>`;
  return;
}

container.innerHTML = sorted.map(job => `
  <article class="job-card">
    <div style="flex:1;">
      <div style="display:flex; align-items:center; gap:10px; flex-wrap:wrap;">
        <h3 style="margin:0; font-size:17px;">
          <a href="../67-job-detail/index.html" style="color:var(--text); text-decoration:none;">${job.title}</a>
        </h3>
        <span class="muted" style="font-size:12px;">&bull; ${job.posted}</span>
      </div>
      <p style="margin:4px 0 8px 0; font-size:14px; font-weight:500; color:var(--sub);">
        ${job.company} &bull; ${job.location} (${job.workMode})
      </p>
      <div style="font-size:13px; color:var(--sub); display:flex; gap:14px; flex-wrap:wrap;">
        <span>💰 <strong>${job.salaryText}</strong></span>
        <span>💼 ${job.workType}</span>
        <span>🎓 ${job.experience}</span>
        <span>🏢 ${job.industry}</span>
      </div>
      <div style="margin-top:6px;">
        ${job.skills.map(s => `<span class="skill-pill">${s}</span>`).join("")}
      </div>
    </div>

    <div class="match-box">
      <div class="number" style="font-size:24px; color:var(--${job.badgeClass});">${job.match}%</div>
      <div style="margin:4px 0 8px 0;">
        <span class="status ${job.badgeClass}" style="font-size:11px;">${job.level}</span>
      </div>
      <a href="../67-job-detail/index.html" class="btn primary" style="text-decoration:none; display:block; font-size:13px; padding:7px 10px;">View Detail</a>
    </div>
  </article>
`).join("");
}

function applyFilters() {
const loc = document.getElementById("filterLocation").value;
const minSal = Number(document.getElementById("filterSalary").value);
const wType = document.getElementById("filterWorkType").value;
const exp = document.getElementById("filterExp").value;
const ind = document.getElementById("filterIndustry").value;

const filtered = JOBS.filter(j => {
  if (loc !== "All" && j.location !== loc) return false;
  if (minSal > 0 && j.salaryMin < minSal) return false;
  if (wType !== "All" && j.workType !== wType) return false;
  if (exp !== "All" && j.experience !== exp) return false;
  if (ind !== "All" && j.industry !== ind) return false;
  return true;
});

renderJobs(filtered);
}

document.getElementById("applyFiltersBtn").addEventListener("click", applyFilters);
document.getElementById("resetFiltersBtn").addEventListener("click", () => {
document.getElementById("filterLocation").value = "All";
document.getElementById("filterSalary").value = "0";
document.getElementById("filterWorkType").value = "All";
document.getElementById("filterExp").value = "All";
document.getElementById("filterIndustry").value = "All";
renderJobs(JOBS);
});

// Initial render sorted by AI match % descending
renderJobs(JOBS);