import React, { useEffect, useId, useRef, useState } from "react";
import { decode } from "../platform.js";
import { t } from "../localization.js";
import { Button, Icon } from "./controls.jsx";

export function RepositoryDialog({ title, close, busy, children }) {
  const name = useId();
  const dialog = useRef();
  useEffect(() => {
    const trigger = document.activeElement;
    const element = dialog.current;
    element.showModal();
    return () => {
      element.close();
      if (trigger?.isConnected) trigger.focus();
    };
  }, []);
  return (
    <dialog
      className="repository-dialog panel"
      ref={dialog}
      aria-labelledby={name}
      aria-busy={busy}
      onCancel={(event) => {
        event.preventDefault();
        if (!busy) close();
      }}
      onClick={(event) => {
        if (!busy && event.target === event.currentTarget) close();
      }}
    >
      <div className="repository-dialog-surface">
        <div className="panel-heading">
          <h2 id={name}>{title}</h2>
          <Button
            type="button"
            icon="close"
            label={t("Close window")}
            disabled={busy}
            onClick={close}
          />
        </div>
        {children}
      </div>
    </dialog>
  );
}

function RepositoryError({ error }) {
  return (
    <p className="field-error repository-error" role="alert">
      {error?.message ?? error ?? ""}
    </p>
  );
}

export function OpenRepository({ controller, request }) {
  const [url, setURL] = useState(request.url ?? "");
  const [branch, setBranch] = useState(request.branch ?? "");
  const [folder, setFolder] = useState(request.folder ?? "");
  const [listing, setListing] = useState(null);
  const [error, setError] = useState(request.error ?? null);
  const [pending, setPending] = useState(false);
  const task = useRef();
  const close = () => {
    controller.showOpen(null);
    if (request.fromLink && !controller.studio.document)
      void controller.studio.router?.navigate("/projects", { replace: true });
  };
  useEffect(() => () => task.current?.abort(), []);

  async function loadBranches() {
    if (!url.trim() || listing?.input === url.trim()) return;
    task.current?.abort();
    const operation = new AbortController();
    task.current = operation;
    setPending(true);
    setError(null);
    try {
      const result = await controller.describe(url.trim(), operation.signal);
      if (operation.signal.aborted) return;
      setListing({ ...result, input: url.trim() });
      setBranch((value) =>
        result.branches.includes(value) ? value : result.repo.defaultBranch,
      );
    } catch (failure) {
      if (!operation.signal.aborted) setError(failure);
    } finally {
      if (!operation.signal.aborted) setPending(false);
    }
  }

  async function submit(event) {
    event.preventDefault();
    task.current?.abort();
    setPending(false);
    setError(null);
    try {
      await controller.open({ url: url.trim(), branch, folder });
    } catch (failure) {
      setError(failure);
    }
  }

  return (
    <RepositoryDialog
      title={t("Open from repository")}
      close={close}
      busy={controller.busy}
    >
      <form className="repository-form" onSubmit={submit}>
        <p className="repository-note">
          {t(
            "Connect to GitHub to open a private repository or publish changes.",
          )}
        </p>
        <label>
          {t("Repository URL")}
          <input
            required
            type="url"
            autoFocus
            autoComplete="off"
            maxLength={512}
            value={url}
            placeholder="https://github.com/owner/repository"
            onBlur={loadBranches}
            onChange={(event) => {
              task.current?.abort();
              setPending(false);
              setURL(event.target.value);
              setListing(null);
              setBranch("");
              setError(null);
            }}
          />
        </label>
        <div className="repository-fields">
          <label>
            {t("Branch")}
            <select
              value={branch}
              disabled={!listing || pending || controller.busy}
              onChange={(event) => setBranch(event.target.value)}
            >
              {!listing && (
                <option value={branch}>{branch || t("Default branch")}</option>
              )}
              {listing?.branches.map((name) => (
                <option key={name}>{name}</option>
              ))}
            </select>
          </label>
          <label>
            {t("Project folder")}
            <input
              spellCheck={false}
              autoComplete="off"
              maxLength={400}
              value={folder}
              placeholder={t("Repository root")}
              onChange={(event) => setFolder(event.target.value)}
            />
          </label>
        </div>
        <div className="repository-connect">
          <Button
            type="button"
            disabled={controller.busy}
            onClick={async () => {
              try {
                await controller.connect(false);
                setListing(null);
                if (url.trim()) await loadBranchesAfterConnect();
              } catch (failure) {
                setError(failure);
              }
            }}
          >
            {controller.provider.identity()
              ? t("Change GitHub account")
              : t("Connect to GitHub")}
          </Button>
          {pending && <span role="status">{t("Loading branches…")}</span>}
        </div>
        <RepositoryError error={error} />
        <footer>
          <Button type="button" disabled={controller.busy} onClick={close}>
            {t("Cancel")}
          </Button>
          <Button
            type="submit"
            className="primary"
            disabled={controller.busy || !url.trim()}
          >
            {controller.busy ? t("Opening project…") : t("Open project")}
          </Button>
        </footer>
      </form>
    </RepositoryDialog>
  );

  async function loadBranchesAfterConnect() {
    try {
      const result = await controller.describe(url.trim());
      setListing({ ...result, input: url.trim() });
      setBranch((value) =>
        result.branches.includes(value) ? value : result.repo.defaultBranch,
      );
      setError(null);
    } catch (failure) {
      setError(failure);
    }
  }
}

function fileKind(kind) {
  if (kind === "added") return t("Added");
  if (kind === "deleted") return t("Deleted");
  return t("Modified");
}

function viewable(path, data) {
  return (
    !!data && data.length < 32768 && /\.(ada|ascn|md|txt|json)$/i.test(path)
  );
}

function FileChanges({ files }) {
  return (
    <ul className="repository-files">
      {files.map(({ path, kind, before, data }) => (
        <li key={path}>
          {viewable(path, before) || viewable(path, data) ? (
            <details>
              <summary>
                {fileKind(kind)} <span>{path}</span>
              </summary>
              {viewable(path, before) && (
                <div>
                  <strong>{t("Before")}</strong>
                  <pre>{decode(before)}</pre>
                </div>
              )}
              {viewable(path, data) && (
                <div>
                  <strong>{t("After")}</strong>
                  <pre>{decode(data)}</pre>
                </div>
              )}
            </details>
          ) : (
            <>
              {fileKind(kind)} <span>{path}</span>
            </>
          )}
        </li>
      ))}
    </ul>
  );
}

export function RepositoryControls({ studio }) {
  const controller = studio.repository;
  const current = controller.current;
  const [mode, setMode] = useState("");
  const [expanded, setExpanded] = useState(false);
  const scope = useRef();
  const trigger = useRef();
  const panelId = useId();
  const [error, setError] = useState(null);
  const [message, setMessage] = useState("");
  const [base, setBase] = useState("");
  const [description, setDescription] = useState("");
  const [carry, setCarry] = useState(true);
  const [review, setReview] = useState([]);
  const [backups, setBackups] = useState([]);

  useEffect(() => {
    if (!expanded) return;
    function outside(event) {
      if (!scope.current?.contains(event.target)) setExpanded(false);
    }
    document.addEventListener("pointerdown", outside, true);
    document.addEventListener("focusin", outside);
    return () => {
      document.removeEventListener("pointerdown", outside, true);
      document.removeEventListener("focusin", outside);
    };
  }, [expanded]);

  function dismiss() {
    trigger.current?.focus();
    setExpanded(false);
  }

  function show(next) {
    setError(null);
    setMessage("");
    setDescription("");
    setMode(next);
    if (next === "pr")
      setBase(
        current.repo.defaultBranch === current.branch
          ? ""
          : current.repo.defaultBranch,
      );
    if (next === "commit") setReview(controller.changes);
    if (next === "changes") controller.backups().then(setBackups, setError);
  }

  async function perform(work, next = "") {
    setError(null);
    try {
      if (await work()) show(next);
    } catch (failure) {
      setError(failure);
      if (!mode) showError(failure);
    }
  }

  function showError(failure) {
    setMode("changes");
    setError(failure);
  }

  const changes = controller.changes;
  const dirty = changes.length > 0;
  const writable = controller.writable;
  const busy = controller.busy;
  const title = {
    changes: t("Changes"),
    create: t("Create branch"),
    commit: t("Review and commit"),
    pr: t("Create draft pull request"),
    discard: t("Discard browser draft?"),
  }[mode];

  return (
    <>
      <div
        className="repository-controls"
        ref={scope}
        onKeyDown={(event) => {
          if (expanded && event.key === "Escape") {
            event.preventDefault();
            event.stopPropagation();
            dismiss();
          }
        }}
      >
        <button
          ref={trigger}
          type="button"
          className="icon-button repository-trigger"
          title={t("Repository")}
          aria-label={t("Repository")}
          aria-expanded={expanded}
          aria-controls={expanded ? panelId : undefined}
          onClick={(event) => {
            event.currentTarget.focus();
            setExpanded(!expanded);
          }}
        >
          <Icon name="branch" />
        </button>
        {expanded && (
          <div
            className="panel repository-popover"
            id={panelId}
            aria-busy={busy}
          >
            <label className="repository-branch" title={current.branch}>
              {t("Branch")}
              <select
                aria-label={t("Branch")}
                value={current.branch}
                disabled={busy}
                onChange={(event) => {
                  const branch = event.target.value;
                  dismiss();
                  if (!branch) show("create");
                  else void perform(() => controller.switchBranch(branch));
                }}
              >
                {current.branches.map((name) => (
                  <option key={name}>{name}</option>
                ))}
                {writable && <option value="">{t("Create branch")}</option>}
              </select>
            </label>
            <Button
              type="button"
              disabled={busy}
              onClick={() => {
                dismiss();
                show("changes");
              }}
            >
              {t("Changes")}
            </Button>
          </div>
        )}
      </div>
      {!!mode && (
        <RepositoryDialog
          key={mode}
          title={title}
          close={() => show("")}
          busy={busy}
        >
          <div className="repository-form">
            <RepositoryError error={error} />
            {mode === "changes" && (
              <>
                <p className="repository-note">
                  {current.repo.owner}/{current.repo.name} · {current.branch}
                </p>
                <p className="repository-note" role="status">
                  {studio.status === "saving"
                    ? t("Saving browser draft…")
                    : studio.status === "draft-error"
                      ? t("Browser draft could not be saved")
                      : dirty
                        ? t("Draft saved in this browser")
                        : t("No uncommitted changes")}
                  {!writable && <> · {t("Read-only on GitHub")}</>}
                </p>
                {current.base !== current.head && (
                  <div>
                    <p className="repository-note">
                      {t(
                        "The branch changed on GitHub. Keep this draft or move it to a new branch",
                      )}
                    </p>
                    <a
                      href={`${current.repo.url}/tree/${current.head}`}
                      target="_blank"
                      rel="noreferrer"
                    >
                      {t("View current revision on GitHub")}
                    </a>
                  </div>
                )}
                {current.lastCommit && (
                  <p className="repository-note">{t("Committed to GitHub")}</p>
                )}
                {current.pullRequest && (
                  <a
                    href={current.pullRequest.url}
                    target="_blank"
                    rel="noreferrer"
                  >
                    {t("View pull request #{0}", current.pullRequest.number)}
                  </a>
                )}
                {dirty && <FileChanges files={changes} />}
                {backups
                  .filter((draft) => draft.id !== current.handle?.id)
                  .map((draft) => (
                    <Button
                      type="button"
                      key={draft.id}
                      disabled={busy}
                      onClick={() =>
                        perform(
                          () => controller.restoreDraft(draft.id),
                          "changes",
                        )
                      }
                    >
                      {t(
                        "Open browser draft from {0}",
                        new Date(draft.updated).toLocaleString(),
                      )}
                    </Button>
                  ))}
                <footer>
                  {studio.status === "draft-error" && (
                    <Button
                      type="button"
                      disabled={busy}
                      onClick={() => perform(() => studio.save())}
                    >
                      {t("Retry saving")}
                    </Button>
                  )}
                  {!writable && (
                    <Button
                      type="button"
                      disabled={busy}
                      onClick={() =>
                        perform(() => controller.connect(), "changes")
                      }
                    >
                      {dirty
                        ? t("Connect to GitHub and keep this draft")
                        : t("Connect to GitHub")}
                    </Button>
                  )}
                  {writable && (
                    <Button
                      type="button"
                      disabled={busy}
                      onClick={() => show("create")}
                    >
                      {t("Create branch")}
                    </Button>
                  )}
                  {dirty && (
                    <Button
                      type="button"
                      disabled={busy}
                      onClick={() => show("discard")}
                    >
                      {t("Discard draft")}
                    </Button>
                  )}
                  <Button
                    type="button"
                    disabled={busy || !writable || !dirty}
                    onClick={() => show("commit")}
                  >
                    {t("Review and commit")}
                  </Button>
                  <Button
                    type="button"
                    className="primary"
                    disabled={
                      busy ||
                      !writable ||
                      !current.branches.some(
                        (branch) => branch !== current.branch,
                      )
                    }
                    onClick={() => show("pr")}
                  >
                    {t("Create draft PR")}
                  </Button>
                </footer>
              </>
            )}
            {mode === "create" && (
              <form
                className="repository-form-fields"
                onSubmit={(event) => {
                  event.preventDefault();
                  void perform(
                    () => controller.createBranch(message, dirty && carry),
                    "changes",
                  );
                }}
              >
                <label>
                  {t("Branch name")}
                  <input
                    autoFocus
                    required
                    maxLength={255}
                    value={message}
                    onChange={(event) => setMessage(event.target.value)}
                  />
                </label>
                {dirty && (
                  <label className="repository-checkbox">
                    <input
                      type="checkbox"
                      checked={carry}
                      onChange={(event) => setCarry(event.target.checked)}
                    />
                    {t("Carry my browser draft to the new branch")}
                  </label>
                )}
                <footer>
                  <Button
                    type="button"
                    disabled={busy}
                    onClick={() => show("changes")}
                  >
                    {t("Cancel")}
                  </Button>
                  <Button type="submit" className="primary" disabled={busy}>
                    {t("Create branch")}
                  </Button>
                </footer>
              </form>
            )}
            {mode === "commit" && (
              <form
                className="repository-form-fields"
                onSubmit={(event) => {
                  event.preventDefault();
                  void perform(
                    () => controller.commit(message.trim(), review),
                    "changes",
                  );
                }}
              >
                <FileChanges files={review} />
                <label>
                  {t("Commit message")}
                  <input
                    autoFocus
                    required
                    maxLength={250}
                    value={message}
                    onChange={(event) => setMessage(event.target.value)}
                  />
                </label>
                <footer>
                  <Button
                    type="button"
                    disabled={busy}
                    onClick={() => show("changes")}
                  >
                    {t("Cancel")}
                  </Button>
                  <Button type="submit" disabled={busy} className="primary">
                    {t("Commit to branch")}
                  </Button>
                </footer>
              </form>
            )}
            {mode === "pr" && (
              <form
                className="repository-form-fields"
                onSubmit={(event) => {
                  event.preventDefault();
                  void perform(
                    () => controller.pullRequest(base, message, description),
                    "changes",
                  );
                }}
              >
                <p className="repository-note">
                  {t("Source branch: {0}", current.branch)}
                </p>
                {dirty && (
                  <p className="repository-note">
                    {t(
                      "The pull request includes committed changes. Your browser draft stays here.",
                    )}
                  </p>
                )}
                <label>
                  {t("Base branch")}
                  <select
                    autoFocus
                    required
                    value={base}
                    onChange={(event) => setBase(event.target.value)}
                  >
                    <option value="" disabled>
                      {t("Choose a branch")}
                    </option>
                    {current.branches
                      .filter((name) => name !== current.branch)
                      .map((name) => (
                        <option key={name}>{name}</option>
                      ))}
                  </select>
                </label>
                <label>
                  {t("Title")}
                  <input
                    required
                    maxLength={256}
                    value={message}
                    onChange={(event) => setMessage(event.target.value)}
                  />
                </label>
                <label>
                  {t("Description")}
                  <textarea
                    rows={3}
                    maxLength={16384}
                    value={description}
                    onChange={(event) => setDescription(event.target.value)}
                  />
                </label>
                <footer>
                  <Button
                    type="button"
                    disabled={busy}
                    onClick={() => show("changes")}
                  >
                    {t("Cancel")}
                  </Button>
                  <Button type="submit" disabled={busy} className="primary">
                    {t("Create draft PR")}
                  </Button>
                </footer>
              </form>
            )}
            {mode === "discard" && (
              <>
                <p className="repository-note">
                  {t(
                    "This removes your uncommitted changes from this browser.",
                  )}
                </p>
                <footer>
                  <Button
                    type="button"
                    disabled={busy}
                    onClick={() => show("changes")}
                  >
                    {t("Cancel")}
                  </Button>
                  <Button
                    type="button"
                    disabled={busy}
                    onClick={() =>
                      perform(() => controller.discardDraft(), "changes")
                    }
                  >
                    {t("Discard draft")}
                  </Button>
                </footer>
              </>
            )}
          </div>
        </RepositoryDialog>
      )}
    </>
  );
}
