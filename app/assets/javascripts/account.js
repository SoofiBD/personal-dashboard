/* Sign-in and onboarding pages. Both work without this file. */
(() => {
  const initPasswordToggles = () => {
    document.querySelectorAll("[data-password-toggle]").forEach((button) => {
      const input = document.getElementById(button.getAttribute("aria-controls"));
      button.hidden = false;
      button.addEventListener("click", () => {
        const reveal = input.type === "password";
        input.type = reveal ? "text" : "password";
        button.textContent = reveal ? button.dataset.hide : button.dataset.show;
      });
    });
  };

  const initAccountRows = (form) => {
    const list = form.querySelector("[data-account-list]");
    const template = form.querySelector("[data-account-template]");
    const add = form.querySelector("[data-add-account]");
    const showRemoveButtons = () => list.querySelectorAll("[data-remove-account]").forEach((button) => { button.hidden = false; });

    add.hidden = false;
    showRemoveButtons();
    add.addEventListener("click", () => {
      list.append(template.content.cloneNode(true));
      showRemoveButtons();
      list.lastElementChild.querySelector("input").focus();
    });
    list.addEventListener("click", (event) => {
      const button = event.target.closest("[data-remove-account]");
      if (!button) return;
      button.closest("[data-account-row]").remove();
      add.focus();
    });
  };

  const initLimitsTotal = (form) => {
    const output = form.querySelector("[data-limits-total]");
    const limits = Array.from(form.querySelectorAll("[data-limit]"));
    const update = () => {
      const format = (value) => `${value.toLocaleString(document.documentElement.lang, { minimumFractionDigits: 2, maximumFractionDigits: 2 })} ${form.elements.currency.value}`;
      const total = limits.reduce((sum, input) => sum + (input.valueAsNumber || 0), 0);
      const income = form.elements.planned_income.valueAsNumber || 0;
      output.hidden = total === 0 || income === 0;
      output.classList.toggle("value-negative", total > income);
      output.textContent = form.dataset.total.replace("{total}", format(total)).replace("{income}", format(income));
    };
    form.addEventListener("input", update);
    update();
  };

  const initSteps = (form) => {
    const panels = Array.from(form.querySelectorAll("[data-step-panel]"));
    const progress = form.querySelector("[data-step-progress]");
    const back = form.querySelector("[data-step-back]");
    const submit = form.querySelector("[type=submit]");
    const finishLabel = submit.textContent;
    let current = 0;

    const show = (index) => {
      current = index;
      panels.forEach((panel, position) => { panel.hidden = position !== index; });
      back.hidden = index === 0;
      submit.textContent = index === panels.length - 1 ? finishLabel : submit.dataset.nextLabel;
      progress.textContent = form.dataset.progress.replace("{current}", index + 1).replace("{total}", panels.length);
    };
    const go = (index) => {
      show(index);
      panels[index].querySelector("h2").focus();
    };

    // The browser cannot point at an invalid field inside a hidden step, so each step is checked here.
    form.noValidate = true;
    form.addEventListener("submit", (event) => {
      const last = current === panels.length - 1;
      const invalid = (last ? form : panels[current]).querySelector("input:invalid, select:invalid");
      if (!last || invalid) event.preventDefault();
      if (invalid) {
        show(panels.findIndex((panel) => panel.contains(invalid)));
        invalid.reportValidity();
      } else if (!last) {
        go(current + 1);
      }
    });
    back.addEventListener("click", () => go(current - 1));
    progress.hidden = false;
    show(Number(form.dataset.step) - 1);
  };

  const init = () => {
    initPasswordToggles();
    const form = document.getElementById("onboarding-form");
    if (!form) return;
    initAccountRows(form);
    initLimitsTotal(form);
    initSteps(form);
  };
  if (document.readyState === "loading") document.addEventListener("DOMContentLoaded", init);
  else init();
})();
