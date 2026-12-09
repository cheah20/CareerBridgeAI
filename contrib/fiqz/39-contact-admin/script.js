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
// 1. Toast logic (Option 2)
const toast = document.getElementById('toastBox');
const toastMsg = document.getElementById('toastMsg');
let toastTimer;

function triggerToast(text) {
  toastMsg.textContent = text;
  toast.classList.add('show');
  clearTimeout(toastTimer);
  toastTimer = setTimeout(() => {
    toast.classList.remove('show');
  }, 3000);
}

// 2. Modal logic (Option 1)
const modal = document.getElementById('reportConfirmModal');
const closeModalBtn = document.getElementById('closeModalBtn');

function triggerModal() {
  modal.showModal();
}

closeModalBtn.addEventListener('click', () => {
  modal.close();
});

// Handle "Save Draft" -> Triggers Toast
document.getElementById('saveDraftBtn').addEventListener('click', () => {
  const subject = document.getElementById('reportSubject').value.trim();
  if (!subject) {
    triggerToast('⚠️ Please enter at least a Subject to save a draft');
  } else {
    triggerToast('Draft report saved to your local session');
  }
});

// Handle "Submit to Admin" -> Triggers Centered Modal
document.getElementById('contactAdminForm').addEventListener('submit', (e) => {
  e.preventDefault();
  triggerModal();
});