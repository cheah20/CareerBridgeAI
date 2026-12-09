// Shared pop-ups, same look as pages 38 and 39.
//   showToast("text", { icon: "✅" })      small note at the right side of the screen (just informs)
//   await showDialog({ ... })              big box in the middle (the user must choose)
//     showDialog({ icon, title, text, okText: "Delete", cancelText: "Cancel" })  -> true / false
//     showDialog({ icon, title, text })                                          -> alert with one button, always true
(function () {
  const css = `
    .cb-toast { position: fixed; bottom: 64px; right: 24px; background: #0f172a; color: #fff; padding: 12px 18px;
      border-radius: 8px; box-shadow: 0 4px 16px rgba(0,0,0,.2); font: 14px/1.4 Inter, system-ui, sans-serif;
      display: flex; align-items: center; gap: 10px; max-width: 360px; opacity: 0; transform: translateY(20px);
      transition: all .25s ease; pointer-events: none; z-index: 9998; }
    .cb-toast.show { opacity: 1; transform: translateY(0); }
    dialog.cb-dialog { border: none; border-radius: 12px; padding: 28px 24px; max-width: 440px; width: 90%;
      box-shadow: 0 20px 25px -5px rgba(0,0,0,.25), 0 10px 10px -5px rgba(0,0,0,.1); font-family: inherit; text-align: center; }
    dialog.cb-dialog::backdrop { background: rgba(15,23,42,.55); backdrop-filter: blur(2px); }
    .cb-dialog .cb-icon { font-size: 42px; margin-bottom: 10px; }
    .cb-dialog h3 { margin: 0 0 8px; font-size: 20px; color: #111827; }
    .cb-dialog p { margin: 0 0 24px; font-size: 14px; color: #4B5563; line-height: 1.6; white-space: pre-line; }
    .cb-dialog .cb-actions { display: flex; gap: 10px; }
    .cb-dialog .cb-actions button { flex: 1; padding: 10px; font: 600 14px inherit; border-radius: 10px; cursor: pointer; border: 1px solid #E1E6ED; background: #fff; color: #111827; }
    .cb-dialog .cb-actions button.cb-ok { background: #2F6FDB; border-color: #2F6FDB; color: #fff; }
    .cb-dialog .cb-actions button.cb-danger { background: #B91C1C; border-color: #B91C1C; color: #fff; }`;
  const style = document.createElement("style");
  style.textContent = css;
  document.head.appendChild(style);

  let toastEl, toastTimer;
  // a page that already has its own showToast keeps it
  window.showToast = window.showToast || function (text, opts = {}) {
    if (!toastEl) {
      toastEl = document.createElement("div");
      toastEl.className = "cb-toast";
      toastEl.setAttribute("role", "status");
      document.body.appendChild(toastEl);
    }
    toastEl.innerHTML = "";
    const icon = document.createElement("span");
    icon.style.fontSize = "18px";
    icon.textContent = opts.icon || "✅";
    const msg = document.createElement("span");
    msg.textContent = text;
    toastEl.append(icon, msg);
    toastEl.classList.add("show");
    clearTimeout(toastTimer);
    toastTimer = setTimeout(() => toastEl.classList.remove("show"), opts.ms || 3500);
  };

  window.showDialog = function ({ icon = "ℹ️", title = "", text = "", okText = "OK", cancelText = null, danger = false }) {
    return new Promise((resolve) => {
      const dlg = document.createElement("dialog");
      dlg.className = "cb-dialog";
      const mk = (tag, cls, txt) => { const e = document.createElement(tag); if (cls) e.className = cls; e.textContent = txt; return e; };
      const actions = document.createElement("div");
      actions.className = "cb-actions";
      let answer = false;
      if (cancelText) {
        const c = mk("button", "", cancelText); c.type = "button";
        c.addEventListener("click", () => { answer = false; dlg.close(); });
        actions.appendChild(c);
      }
      const ok = mk("button", danger ? "cb-danger" : "cb-ok", okText); ok.type = "button";
      ok.addEventListener("click", () => { answer = true; dlg.close(); });
      actions.appendChild(ok);
      dlg.append(mk("div", "cb-icon", icon), mk("h3", "", title), mk("p", "", text), actions);
      dlg.addEventListener("close", () => { dlg.remove(); resolve(cancelText ? answer : true); });
      document.body.appendChild(dlg);
      dlg.showModal();
    });
  };

  // ---- Default for every page: buttons written as <button data-demo="text"> ----
  // Normal buttons show a toast. Red buttons (class "danger": Close, Delete, Reject ...) ask first in a centre box.
  // This runs before the page's own click code, so the old plain-text message no longer appears.
  document.addEventListener("click", async (e) => {
    const btn = e.target.closest && e.target.closest("[data-demo]");
    if (!btn) return;
    e.stopPropagation();
    e.preventDefault();
    const label = btn.textContent.trim();
    if (btn.classList.contains("danger")) {
      const yes = await window.showDialog({
        icon: "⚠️",
        title: "Please confirm",
        text: `Do you want to continue with "${label}"?`,
        okText: label,
        cancelText: "Cancel",
        danger: true,
      });
      if (!yes) return;
    }
    window.showToast(btn.dataset.demo, { icon: "✅" });
  }, true);
})();
