/* PDF, assistant and learning pages. Texts come from data attributes filled by t(...). */
(() => {
  // A signed-out or failing server answers with a page instead of JSON.
  const readJson = async (response) => {
    const json = !response.redirected && (response.headers.get("Content-Type") || "").includes("json");
    return json ? response.json() : null;
  };

  const initPdfUpload = () => {
    const form = document.querySelector("[data-pdf-upload]");
    if (!form) return;
    const input = form.querySelector("input[type='file']");
    const name = form.querySelector("[data-file-name]");
    const error = form.querySelector("[data-upload-error]");
    const submit = form.querySelector("button[type='submit']");
    const placeholder = name.textContent;
    const label = submit.textContent;

    input.addEventListener("change", () => {
      const file = input.files[0];
      const tooLarge = Boolean(file && file.size > Number(form.dataset.maxBytes));
      name.textContent = file ? file.name : placeholder;
      error.textContent = tooLarge ? form.dataset.tooLarge : "";
      error.hidden = !tooLarge;
      input.setCustomValidity(tooLarge ? form.dataset.tooLarge : "");
      if (file && !tooLarge) submit.focus();
    });
    ["dragenter", "dragover"].forEach((type) => input.addEventListener(type, () => input.parentElement.classList.add("is-dragging")));
    ["dragleave", "drop"].forEach((type) => input.addEventListener(type, () => input.parentElement.classList.remove("is-dragging")));
    form.addEventListener("submit", () => {
      submit.disabled = true;
      submit.textContent = form.dataset.uploading;
    });
    // Back button: the page can return from cache with the button still disabled.
    window.addEventListener("pageshow", () => {
      submit.disabled = false;
      submit.textContent = label;
    });
  };

  // Asks for the status only, and reloads once when it changes.
  const initConversionStatus = () => {
    const panel = document.querySelector("[data-conversion-status]");
    if (!panel) return;
    let failures = 0;

    const stop = (message) => {
      panel.classList.add("is-stopped");
      panel.querySelector("[data-conversion-message]").textContent = message;
    };
    const poll = async () => {
      try {
        const response = await fetch(panel.dataset.statusUrl, {headers: {"Accept": "application/json"}});
        if (response.redirected || response.status === 401) return stop(panel.dataset.signedOut);
        const payload = response.ok && await readJson(response);
        if (!payload) throw new Error("unexpected response");
        if (payload.status !== "processing") return window.location.reload();
        failures = 0;
      } catch (_) {
        failures += 1;
        if (failures >= 5) return stop(panel.dataset.offline);
      }
      window.setTimeout(poll, 2000);
    };
    window.setTimeout(poll, 1000);
  };

  const initAssistant = () => {
    const shell = document.querySelector("[data-ai-chat]");
    if (!shell) return;
    const text = JSON.parse(shell.dataset.strings);
    const form = shell.querySelector("[data-ai-form]");
    const input = form.querySelector("textarea");
    const submit = form.querySelector("button[type='submit']");
    const messages = shell.querySelector("[data-ai-messages]");
    const pendingActions = shell.querySelector("[data-ai-pending]");
    const prompts = shell.querySelector("[data-ai-prompts]");
    const clear = shell.querySelector("[data-ai-clear]");
    const feedback = shell.querySelector("[data-ai-feedback]");
    const csrfToken = document.querySelector("meta[name='csrf-token']")?.content || "";
    const draftKey = `ai-draft-${shell.dataset.userId}`;
    let sending = false;

    // The draft survives a reload or signing in again, and is removed once the message is answered.
    const saveDraft = () => (input.value ? sessionStorage.setItem(draftKey, input.value) : sessionStorage.removeItem(draftKey));
    if (!input.value) input.value = sessionStorage.getItem(draftKey) || "";
    input.addEventListener("input", saveDraft);

    const say = (message, {error = false, link = null} = {}) => {
      feedback.textContent = message;
      feedback.classList.toggle("is-error", error);
      if (link) {
        const anchor = document.createElement("a");
        anchor.href = link.href;
        anchor.textContent = link.label;
        feedback.append(" ", anchor);
      }
    };
    const scrollToEnd = () => { messages.scrollTop = messages.scrollHeight; };
    const addMessage = (role, content, waiting = false) => {
      const article = document.createElement("article");
      article.className = `chat-message is-${role}${waiting ? " is-waiting" : ""}`;
      const author = document.createElement("p");
      author.className = "chat-author";
      author.textContent = text[role];
      const body = document.createElement("div");
      body.className = "chat-text";
      body.textContent = content;
      article.append(author, body);
      messages.append(article);
      scrollToEnd();
      return article;
    };
    const request = async (url, method, body) => {
      let response;
      try {
        response = await fetch(url, {
          method,
          headers: {"Accept": "application/json", "Content-Type": "application/json", "X-CSRF-Token": csrfToken},
          body: body && JSON.stringify(body)
        });
      } catch (_) {
        throw new Error(text.offline);
      }
      const payload = await readJson(response).catch(() => null);
      if (response.ok && payload) return payload;
      const signedOut = response.redirected || response.status === 401;
      throw Object.assign(new Error(payload?.error || (signedOut ? text.signed_out : text.server_error)), {signedOut});
    };

    const send = async (message) => {
      const content = message.trim();
      if (!content || sending || submit.disabled) return;
      sending = true;
      submit.disabled = true;
      input.value = content;
      saveDraft();
      shell.querySelector("[data-ai-greeting]")?.remove();
      const own = addMessage("user", content);
      const reply = addMessage("assistant", text.thinking, true);
      input.value = "";
      say("");

      try {
        const payload = await request(form.action, "POST", {message: content});
        reply.classList.remove("is-waiting");
        reply.querySelector(".chat-text").textContent = payload.response;
        pendingActions.innerHTML = payload.pending_html;
        if (prompts) prompts.hidden = true;
        // Something typed while waiting is kept as the new draft.
        saveDraft();
        if (pendingActions.querySelector("form")) say(text.needs_approval);
        scrollToEnd();
      } catch (error) {
        own.remove();
        reply.remove();
        input.value = input.value ? `${content}\n${input.value}` : content;
        saveDraft();
        say(error.message, {error: true, link: error.signedOut ? {href: shell.dataset.signInUrl, label: text.sign_in} : null});
      } finally {
        sending = false;
        submit.disabled = false;
        input.focus();
      }
    };

    form.addEventListener("submit", (event) => {
      event.preventDefault();
      send(input.value);
    });
    input.addEventListener("keydown", (event) => {
      if (event.key !== "Enter" || event.shiftKey || event.isComposing || !window.matchMedia("(hover: hover)").matches) return;
      event.preventDefault();
      send(input.value);
    });
    prompts?.addEventListener("click", (event) => {
      const button = event.target.closest("button");
      if (!button) return;
      // Prompts that need more from the user are only written into the box.
      if (button.dataset.fill !== undefined) {
        input.value = button.dataset.prompt;
        saveDraft();
        input.focus();
      } else {
        send(button.dataset.prompt);
      }
    });
    clear?.addEventListener("click", async () => {
      if (!window.confirm(text.clear_confirm)) return;
      try {
        await request(clear.dataset.url, "DELETE");
        messages.replaceChildren();
        addMessage("assistant", text.cleared);
      } catch (error) {
        say(error.message, {error: true});
      }
    });
    scrollToEnd();
  };

  const init = () => {
    initPdfUpload();
    initConversionStatus();
    initAssistant();
  };
  if (document.readyState === "loading") document.addEventListener("DOMContentLoaded", init);
  else init();
})();
