/* Shared behaviour on every page. Area code lives in finance.js, documents.js and account.js. */
(() => {
  // button_to puts data-confirm on the button, form: {data:} on the form.
  document.addEventListener("submit", (event) => {
    const message = event.submitter?.dataset.confirm || event.target.dataset?.confirm;
    if (message && !window.confirm(message)) event.preventDefault();
  });

  document.addEventListener("change", (event) => {
    if (event.target.matches("[data-auto-submit]")) event.target.form?.requestSubmit();
  });

  const initQuickAdd = () => {
    const dialog = document.querySelector("[data-quick-add]");
    if (!dialog) return;

    document.querySelectorAll("[data-quick-add-open]").forEach((trigger) => {
      trigger.addEventListener("click", (event) => {
        event.preventDefault();
        dialog.showModal();
      });
    });
    dialog.addEventListener("click", (event) => {
      if (event.target === dialog) dialog.close();
    });

    const showKind = (kind) => {
      dialog.querySelectorAll("[data-quick-add-for]").forEach((section) => {
        const active = section.dataset.quickAddFor === kind;
        section.hidden = !active;
        if (section.matches("fieldset")) section.disabled = !active;
        else section.querySelectorAll("select").forEach((select) => { select.disabled = !active; });
      });
    };
    const kinds = dialog.querySelectorAll("[data-quick-add-kind]");
    kinds.forEach((input) => input.addEventListener("change", () => showKind(input.value)));
    const checked = Array.from(kinds).find((input) => input.checked);
    if (checked) showKind(checked.value);
  };

  if (document.readyState === "loading") document.addEventListener("DOMContentLoaded", initQuickAdd);
  else initQuickAdd();
})();

// Keep the native file input for keyboard access, validation and file dialogs.
(() => {
  const enhanceFileInputs = () => {
    const tr = document.documentElement.lang.toLowerCase().startsWith("tr");
    document.querySelectorAll('input[type="file"]').forEach((input) => {
      if (input.closest('.file-picker')) return;
      const wrapper = document.createElement('div');
      wrapper.className = 'file-picker';
      const button = document.createElement('span');
      button.className = 'file-picker-button';
      button.textContent = tr ? 'Dosya seç' : 'Choose file';
      button.setAttribute('aria-hidden', 'true');
      const status = document.createElement('span');
      status.className = 'file-picker-status';
      status.setAttribute('aria-live', 'polite');
      const update = () => {
        const files = Array.from(input.files || []);
        status.textContent = files.length ? files.map(file => file.name).join(', ') : (tr ? 'Henüz dosya seçilmedi' : 'No file selected');
        wrapper.classList.toggle('has-file', files.length > 0);
      };
      input.before(wrapper);
      wrapper.append(input, button, status);
      input.addEventListener('change', update);
      input.form?.addEventListener('reset', () => requestAnimationFrame(update));
      update();
    });
  };
  if (document.readyState === 'loading') document.addEventListener('DOMContentLoaded', enhanceFileInputs);
  else enhanceFileInputs();
})();
