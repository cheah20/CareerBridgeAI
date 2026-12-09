const CB_API_BASE = window.CB_API_BASE || "http://127.0.0.1:8000";

async function api(path, options = {}) {
  const res = await fetch(CB_API_BASE + path, {
    headers: { "Content-Type": "application/json" },
    ...options,
    body: options.body ? JSON.stringify(options.body) : undefined,
  });
  if (!res.ok) {
    let detail = res.statusText;
    try { detail = JSON.stringify((await res.json()).detail ?? detail); } catch (_) {}
    throw new Error(`${res.status} ${detail}`);
  }
  return res.json();
}

function mountApiBadge() {
  const pill = document.createElement("button");
  pill.type = "button";
  pill.title = "Click to check the API again";
  pill.style.cssText =
    "position:fixed;right:16px;bottom:16px;z-index:9999;border:1px solid #E1E6ED;border-radius:999px;" +
    "padding:7px 14px;font:600 13px Inter,system-ui,sans-serif;background:#fff;cursor:pointer;" +
    "box-shadow:0 2px 6px rgba(17,24,39,.12)";
  document.body.appendChild(pill);
  async function check() {
    pill.textContent = "● API: checking…";
    pill.style.color = "#4B5563";
    try {
      await api("/health");
      pill.textContent = "● API connected";
      pill.style.color = "#15803D";
    } catch (_) {
      pill.textContent = "● API offline (showing sample data)";
      pill.style.color = "#B91C1C";
    }
  }
  pill.addEventListener("click", check);
  check();
}
document.addEventListener("DOMContentLoaded", mountApiBadge);