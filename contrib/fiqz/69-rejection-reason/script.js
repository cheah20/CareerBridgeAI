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

const statusSelect = document.getElementById("statusSelect");
const rejectionBox = document.getElementById("rejectionReasonBox");
const rejectionReason = document.getElementById("rejectionReason");
const statusForm = document.getElementById("statusForm");
const statusError = document.getElementById("statusError");
const currentBadge = document.getElementById("currentBadge");
const toast = document.getElementById("toastBanner");

function showToast(text) {
  toast.textContent = text;
  toast.classList.add("show");
  setTimeout(() => toast.classList.remove("show"), 3200);
}

function toggleRejectionBox() {
  const isRejected = statusSelect.value === "Rejected";
  rejectionBox.style.display = isRejected ? "block" : "none";
  rejectionReason.required = isRejected;
  statusError.style.display = "none";
}

statusSelect.addEventListener("change", toggleRejectionBox);
toggleRejectionBox();

statusForm.addEventListener("submit", (e) => {
  e.preventDefault();
  const stage = statusSelect.value;

  if (stage === "Rejected") {
    if (!rejectionReason.value) {
      statusError.textContent = "Please choose one fixed rejection reason before updating status.";
      statusError.style.display = "block";
      return;
    }
    statusError.style.display = "none";
    currentBadge.textContent = "Rejected (" + rejectionReason.value + ")";
    currentBadge.className = "status bad";
    showToast("Status updated to Rejected — Reason: " + rejectionReason.value);
  } else {
    statusError.style.display = "none";
    currentBadge.textContent = stage;
    currentBadge.className = stage === "Hired" || stage === "Offer" || stage === "Shortlisted" ? "status ok" : "status warn";
    showToast("Status updated to " + stage + " (Audit logged).");
  }
});

const interviewForm = document.getElementById("interviewForm");
const modal = document.getElementById("interviewModal");
const closeModalBtn = document.getElementById("closeModalBtn");

interviewForm.addEventListener("submit", (e) => {
  e.preventDefault();
  currentBadge.textContent = "Interview";
  currentBadge.className = "status ok";
  modal.showModal();
});

closeModalBtn.addEventListener("click", () => modal.close());