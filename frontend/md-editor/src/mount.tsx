import { StrictMode } from "react";
import { createRoot } from "react-dom/client";
import { WorkspaceApp, type ViewMode } from "./editor/WorkspaceApp";
import { createSession, type AiConfig, type EditorSession, type MountOptions } from "./rails-adapter";
import "./styles.css";

function readJson<T>(value: string | null, fallback: T): T {
  if (!value) return fallback;
  try {
    return JSON.parse(value) as T;
  } catch {
    return fallback;
  }
}

function mountWorkspace(el: HTMLElement, opts: MountOptions): EditorSession {
  const source = el.querySelector<HTMLTextAreaElement>("[data-mde-source]");
  const initial = opts.initialContent || source?.value || "";
  const assetMap = opts.assetMap || readJson<Record<string, string>>(el.getAttribute("data-mde-assets"), {});
  const mode = (el.getAttribute("data-mde-mode") as ViewMode) || opts.initialMode || "split";

  const labels = readJson<Record<string, string>>(el.getAttribute("data-mde-strings"), {});

  let contentApi: { getContent: () => string; setContent: (c: string) => void } | null = null;

  // Export forms + save hooks live in the workspace section around the mount.
  const workspace = el.closest("[data-document-workspace]") ?? el;

  const mirror = (c: string) => {
    if (source) source.value = c;
    workspace.querySelectorAll<HTMLInputElement>("[data-mde-export]").forEach((input) => {
      input.value = c;
    });
    opts.onChange?.(c);
  };

  const root = createRoot(el.querySelector("[data-mde-app]") ?? el);
  root.render(
    <StrictMode>
      <WorkspaceApp
        initialContent={initial}
        labels={labels}
        assetMap={assetMap}
        aiConfig={opts.aiConfig ?? null}
        initialMode={mode}
        onContent={mirror}
        contentApiRef={(api) => {
          contentApi = api;
        }}
      />
    </StrictMode>
  );

  const getContent = () => contentApi?.getContent() ?? initial;
  const session = createSession(getContent, {
    aiConfig: opts.aiConfig ?? null,
    onDestroy: () => root.unmount(),
  });
  const full: EditorSession = {
    ...session,
    setContent: (c: string) => contentApi?.setContent(c),
  };
  (el as HTMLElement & { _mdSession?: EditorSession })._mdSession = full;

  // The bundle owns save/copy/gallery-insert on pages it mounts (the legacy
  // application.js workspace init skips [data-md-editor] roots).
  const feedback = workspace.querySelector("[data-workspace-feedback]");
  const say = (msg: string) => {
    if (feedback) feedback.textContent = msg;
  };
  const csrf = () => document.querySelector<HTMLMetaElement>("meta[name='csrf-token']")?.content || "";

  workspace.querySelectorAll("[data-copy-markdown]").forEach((btn) => {
    btn.addEventListener("click", async () => {
      try {
        await navigator.clipboard.writeText(getContent());
        say(labels.copied);
      } catch {
        say(labels.copy_failed);
      }
    });
  });

  workspace.querySelectorAll("[data-save-markdown]").forEach((btn) => {
    btn.addEventListener("click", async () => {
      const url = (btn as HTMLElement).dataset.saveUrl;
      if (!url) return;
      const button = btn as HTMLButtonElement;
      button.disabled = true;
      say(labels.saving);
      try {
        const response = await fetch(url, {
          method: "PATCH",
          headers: { "Content-Type": "application/json", Accept: "application/json", "X-CSRF-Token": csrf() },
          body: JSON.stringify({ document_conversion: { markdown_content: getContent() } }),
        });
        // An expired session redirects to the login page instead of answering with JSON.
        const result: { error?: string; updated_at?: string } = await response.json().catch(() => ({}));
        if (response.ok && result.updated_at) say(labels.saved);
        else say(response.redirected || response.status === 401 ? labels.signed_out : result.error || labels.save_failed);
      } catch {
        say(labels.save_failed);
      } finally {
        button.disabled = false;
      }
    });
  });

  // Gallery insert buttons live outside the mount root.
  document.querySelectorAll("[data-insert-image]").forEach((btn) => {
    btn.addEventListener("click", () => {
      const b = btn as HTMLElement;
      const snippet = `![${b.dataset.imageAlt || ""}](images/${b.dataset.imageFilename || ""})`;
      const current = getContent();
      const prefix = current && !current.endsWith("\n") ? "\n\n" : "";
      full.setContent(`${current}${prefix}${snippet}\n\n`);
      say(labels.image_added);
    });
  });

  return full;
}

function autoMount() {
  document.querySelectorAll<HTMLElement>("[data-md-editor]").forEach((el) => {
    if ((el as HTMLElement & { _mdMounted?: boolean })._mdMounted) return;
    (el as HTMLElement & { _mdMounted?: boolean })._mdMounted = true;
    const opts: MountOptions = {
      initialContent: el.getAttribute("data-mde-initial") ?? "",
      onSave: () => undefined,
      assetMap: readJson(el.getAttribute("data-mde-assets"), {}),
    };
    mountWorkspace(el, opts);
  });
}

if (document.readyState === "loading") {
  document.addEventListener("DOMContentLoaded", autoMount);
} else {
  autoMount();
}

export { mountWorkspace, autoMount };
export type { AiConfig, EditorSession, MountOptions };
