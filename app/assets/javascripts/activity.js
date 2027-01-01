/* Transaction and account pages. Everything here only improves forms that also work without JavaScript. */
(() => {
  // Live filter: swaps the [data-live] parts and leaves the form alone, so focus and typing are kept.
  const initLiveFilter = () => {
    const form = document.querySelector("form[data-live-filter]");
    if (!form) return;
    let timer;
    let request;

    const update = async () => {
      clearTimeout(timer);
      request?.abort();
      const current = request = new AbortController();
      const url = new URL(form.action);
      new FormData(form).forEach((value, key) => { if (value) url.searchParams.append(key, value); });
      const parts = document.querySelectorAll("[data-live]");
      parts.forEach((part) => part.setAttribute("aria-busy", "true"));
      try {
        const response = await fetch(url, { signal: current.signal });
        const page = new DOMParser().parseFromString(await response.text(), "text/html");
        if (current.signal.aborted) return;
        if (!response.ok || !page.querySelector("form[data-live-filter]")) throw new Error("unexpected response");
        parts.forEach((part) => part.replaceWith(page.getElementById(part.id)));
        history.replaceState(null, "", url);
        document.querySelector("[data-live-status]").textContent = document.querySelector("[data-live-count]").textContent;
      } catch (error) {
        // Signed out or offline: a normal page load shows what is wrong.
        if (error.name !== "AbortError") window.location.assign(url);
      }
    };

    form.addEventListener("input", () => {
      clearTimeout(timer);
      timer = setTimeout(update, 250);
    });
    form.addEventListener("submit", (event) => {
      event.preventDefault();
      form.querySelector("details").open = false;
      update();
    });
  };

  // Shows only the categories of the chosen kind.
  const initKindForm = () => {
    const form = document.querySelector("form[data-kind-form]");
    const select = form?.querySelector("[data-category-select]");
    if (!select) return;
    const blank = select.options[0];
    const groups = Array.from(select.querySelectorAll("optgroup"));
    const showKind = () => {
      const kind = form.querySelector("[data-kind-choice]:checked")?.value;
      const selected = select.value;
      select.replaceChildren(blank, ...groups.filter((group) => group.dataset.kind === kind));
      select.value = Array.from(select.options).some((option) => option.value === selected) ? selected : "";
    };
    form.querySelectorAll("[data-kind-choice]").forEach((input) => input.addEventListener("change", showKind));
    showKind();
  };

  const initCurrency = () => {
    document.querySelectorAll("select[data-currency-source]").forEach((select) => {
      const label = select.form.querySelector("[data-currency-label]");
      const show = () => { label.textContent = select.selectedOptions[0]?.dataset.currency || select.value; };
      select.addEventListener("change", show);
      show();
    });
  };

  // Suggests a category from the note, never over one the user picked.
  const initCategorySuggestion = () => {
    const note = document.querySelector("[data-category-suggestion-url]");
    const select = note?.form.querySelector("[data-category-select]");
    if (!select) return;
    const hint = note.form.querySelector("[data-suggestion-hint]");
    let picked = select.value !== "";
    let timer;
    let request;
    const stop = () => { clearTimeout(timer); request?.abort(); };

    select.addEventListener("change", () => { picked = true; hint.hidden = true; stop(); });
    note.form.querySelectorAll("[data-kind-choice]").forEach((input) => input.addEventListener("change", () => { stop(); hint.hidden = true; }));
    note.addEventListener("input", () => {
      stop();
      if (picked || note.value.trim().length < 2) return;
      timer = setTimeout(async () => {
        const current = request = new AbortController();
        const kind = note.form.querySelector("[data-kind-choice]:checked")?.value || "";
        try {
          const response = await fetch(`${note.dataset.categorySuggestionUrl}?${new URLSearchParams({ note: note.value, kind })}`, { signal: current.signal });
          if (!response.ok) return;
          const id = (await response.json()).category_id;
          if (picked || current.signal.aborted || !id || !Array.from(select.options).some((option) => option.value === id)) return;
          select.value = id;
          hint.hidden = false;
        } catch {
          // A suggestion is optional; the form works without it.
        }
      }, 250);
    });
  };

  const init = () => {
    initLiveFilter();
    initKindForm();
    initCurrency();
    initCategorySuggestion();
  };
  if (document.readyState === "loading") document.addEventListener("DOMContentLoaded", init);
  else init();
})();
