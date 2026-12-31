// The copy button. Everything else on the site works without scripts.
for (const b of document.querySelectorAll(".copy")) {
  const label = b.textContent;
  b.addEventListener("click", async () => {
    await navigator.clipboard.writeText(b.parentElement.querySelector("code").textContent);
    b.textContent = b.dataset.done;
    setTimeout(() => { b.textContent = label; }, 1600);
  });
}
