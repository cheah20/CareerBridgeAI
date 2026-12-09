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
// Pop-ups come from ../_shared/popup.js: showToast() = small note on the right, showDialog() = big box in the middle.
const jobForm = document.getElementById("jobForm");

if (jobForm) {
  // 1. Submit: check the fields, ask the recruiter to confirm, then save through the API
  jobForm.addEventListener("submit", async (e) => {
    e.preventDefault();

    const title = document.getElementById("jobTitle").value.trim();
    const desc = document.getElementById("jobDesc").value.trim();
    const skills = document.getElementById("requiredSkills").value.trim();
    const loc = document.getElementById("location").value.trim();
    const date = document.getElementById("closingDate").value.trim();

    if (!title || !desc || !skills || !loc || !date) {
      await showDialog({
        icon: "⚠️",
        title: "Required fields are empty",
        text: "Please complete all fields marked with * before submitting.",
        okText: "Understood",
      });
      return;
    }

    const yes = await showDialog({
      icon: "📨",
      title: "Submit this job?",
      text: `"${title}" will be sent to the Admin review queue. Job Seekers can see it only after it is approved.`,
      okText: "Submit job",
      cancelText: "Cancel",
    });
    if (!yes) return;
    await saveJob("Job submitted");
  });

  // 2. Save as Draft (needs only a title)
  const draftBtn = document.getElementById("draftBtn");
  if (draftBtn) {
    draftBtn.addEventListener("click", async () => {
      if (!document.getElementById("jobTitle").value.trim()) {
        showToast("Enter at least a Job Title to save a draft.", { icon: "⚠️" });
        return;
      }
      await saveJob("Draft saved");
    });
  }
}

// ---- Connected to the back end ----
const extractBtn = document.getElementById("extractBtn");

function apiDownDialog(err) {
  return showDialog({
    icon: "🔌",
    title: "Cannot reach the API",
    text: "Start it in the 70-backend-api folder with:  fastapi dev main.py\n\n(" + err.message + ")",
    okText: "Understood",
  });
}

// Task #71: send the description, get the skills back.
if (extractBtn) {
  extractBtn.addEventListener("click", async () => {
    const text = document.getElementById("jobDesc").value.trim();
    if (!text) { showToast("Write a job description first.", { icon: "⚠️" }); return; }
    const label = extractBtn.textContent;
    extractBtn.disabled = true;
    extractBtn.textContent = "Reading the description…";
    try {
      const out = await api("/jobs/extract-skills", { method: "POST", body: { text } });
      document.getElementById("requiredSkills").value = out.required.join(", ");
      showToast(
        out.nice_to_have.length
          ? `Found ${out.required.length} required skills. Nice to have: ${out.nice_to_have.join(", ")}`
          : `Found ${out.required.length} required skills.`,
        { icon: "✨" }
      );
    } catch (err) {
      await apiDownDialog(err);
    } finally {
      extractBtn.disabled = false;
      extractBtn.textContent = label;
    }
  });
}

// POST /jobs. The API saves every new job as a draft (see 70-backend-api/NOTES.md).
async function saveJob(okText) {
  const val = (id) => document.getElementById(id).value.trim();
  try {
    let company = "Example Sdn Bhd";
    try { company = (await api("/company")).name || company; } catch (_) {}
    const minSalary = parseInt(val("salaryRange").replace(/,/g, ""), 10) || 0; // "3,500 - 4,800" -> 3500
    const job = await api("/jobs", {
      method: "POST",
      body: {
        title: val("jobTitle"),
        company,
        location: val("location"),
        min_salary: minSalary,
        work_type: val("workType"),
        experience_level: val("expLevel"),
        description: val("jobDesc"),
        skills: val("requiredSkills").split(",").map((x) => x.trim()).filter(Boolean),
      },
    });
    showToast(`${okText}: job #${job.id} "${job.title}" (status: ${job.status})`, { icon: "✅" });
  } catch (err) {
    await apiDownDialog(err);
  }
}