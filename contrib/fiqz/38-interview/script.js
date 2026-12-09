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

const modal = document.getElementById('confirmModal');
const modalMsg = document.getElementById('modalMsg');
const closeModalBtn = document.getElementById('closeModalBtn');

function triggerModal(text) {
  if (text) modalMsg.innerHTML = text;
  modal.showModal();
}

closeModalBtn.addEventListener('click', () => {
  modal.close();
});

const statusSelect = document.getElementById('statusSelect');
const rejectReasonBox = document.getElementById('rejectReasonBox');
const rejectReasonSelect = document.getElementById('rejectReasonSelect');
const statusError = document.getElementById('statusError');
const badge = document.getElementById('currentStatusBadge');

function syncRejectionBox() {
  const isRejected = statusSelect.value === 'Rejected';
  rejectReasonBox.style.display = isRejected ? 'block' : 'none';
  rejectReasonSelect.required = isRejected;
  statusError.style.display = 'none';
}

statusSelect.addEventListener('change', syncRejectionBox);
syncRejectionBox();

document.getElementById('statusOnlyForm').addEventListener('submit', (e) => {
  e.preventDefault();
  const selected = statusSelect.value;

  if (selected === 'Rejected') {
    const reason = rejectReasonSelect.value;
    if (!reason) {
      statusError.textContent = '⚠️ Please choose one fixed rejection reason before updating status.';
      statusError.style.display = 'block';
      return;
    }
    statusError.style.display = 'none';
    badge.textContent = `Rejected — ${reason}`;
    badge.className = 'status bad';
    triggerToast(`Status changed to "Rejected" (Reason: ${reason})`);
  } else {
    statusError.style.display = 'none';
    badge.textContent = selected;
    badge.className = 'status ok';
    triggerToast(`Status changed to "${selected}" (Audit logged)`);
  }
});

document.getElementById('interviewScheduleForm').addEventListener('submit', (e) => {
  e.preventDefault();
  const date = document.getElementById('interviewDate').value;
  const time = document.getElementById('interviewTime').value;
  badge.textContent = 'Interview';
  badge.className = 'status ok';

  triggerModal(`Interview confirmed for <strong>${date} at ${time} (MYT)</strong>.<br>Email invitation dispatched to <strong>aina.example@email.test</strong> and status updated to <strong>Interview</strong>.`);
});