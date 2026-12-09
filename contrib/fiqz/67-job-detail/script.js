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

const applyModal = document.getElementById("applyModal");
const openApplyBtn = document.getElementById("openApplyBtn");
const sideApplyBtn = document.getElementById("sideApplyBtn");
const cancelApplyBtn = document.getElementById("cancelApplyBtn");
const applyForm = document.getElementById("applyForm");
const appliedBanner = document.getElementById("appliedBanner");

function openModal() {
  applyModal.showModal();
}

openApplyBtn.addEventListener("click", openModal);
sideApplyBtn.addEventListener("click", openModal);
cancelApplyBtn.addEventListener("click", () => applyModal.close());

applyForm.addEventListener("submit", (e) => {
  e.preventDefault();
  applyModal.close();
  openApplyBtn.textContent = "Applied ✓";
  openApplyBtn.disabled = true;
  sideApplyBtn.textContent = "Application Submitted ✓";
  sideApplyBtn.disabled = true;
  appliedBanner.style.display = "block";
});