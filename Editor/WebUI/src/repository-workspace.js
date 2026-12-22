import { validate } from "./documents.js";
import { GitHubRepository, projectFolder } from "./github-repository.js";
import { LocalizedError } from "./localization.js";
import { json } from "./platform.js";
import { GitHubAuthorization } from "./repository-auth.js";
import { repositoryDrafts } from "./repository-drafts.js";

function projectSnapshot(snapshot) {
  const clean = { ...snapshot, messages: [] };
  validate(clean);
  return clean;
}

export function repositoryChanges(base, current) {
  const originals = new Map(base.files.map(({ path, data }) => [path, data]));
  const modified = [];
  for (const { path, data } of current.files) {
    const before = originals.get(path);
    originals.delete(path);
    if (before !== data)
      modified.push({
        path,
        data,
        before,
        kind: before === undefined ? "added" : "modified",
      });
  }
  for (const [path, before] of originals)
    modified.push({ path, before, kind: "deleted" });
  return modified.sort((a, b) => a.path.localeCompare(b.path));
}

export function repositoryHref({ url, branch, folder }) {
  const params = new URLSearchParams({ repo: url });
  if (branch) params.set("branch", branch);
  if (folder) params.set("folder", folder);
  return `/projects#${params}`;
}

export class RepositoryWorkspace {
  current = null;
  openForm = null;
  busy = false;

  constructor(
    studio,
    {
      auth = new GitHubAuthorization(),
      provider,
      drafts = repositoryDrafts,
    } = {},
  ) {
    this.studio = studio;
    this.auth = auth;
    this.provider = provider ?? new GitHubRepository({ access: auth.access });
    this.drafts = drafts;
  }

  get writable() {
    return (
      !!this.current?.repo.writable &&
      this.provider.identity() === this.current.identity
    );
  }

  get changes() {
    if (!this.current || !this.studio.snapshot) return [];
    return repositoryChanges(this.current.baseline, this.studio.snapshot);
  }

  showOpen(request = {}) {
    this.openForm = request;
    this.studio.emit();
  }

  async operate(work) {
    if (this.busy || this.studio.admitting || this.studio.leaving) return false;
    this.busy = true;
    this.studio.emit();
    try {
      return await work();
    } finally {
      this.busy = false;
      this.studio.emit();
    }
  }

  async describe(url, signal) {
    const repo = await this.provider.describe(url, signal);
    const branches = await this.provider.branches(repo, signal);
    if (!branches.length)
      throw new LocalizedError("This repository has no branches");
    return { repo, branches };
  }

  async connect(attachToOpenWorkspace = true) {
    return this.operate(async () => {
      const current = attachToOpenWorkspace ? this.current : null;
      await this.auth.connect();
      if (!current) return true;
      await this.studio.save();
      const info = await this.describe(current.repo.url);
      const identity = this.provider.identity();
      if (current.identity && identity !== current.identity)
        throw new LocalizedError(
          "Sign in with the GitHub account that opened this project",
        );
      if (current.identity === identity) {
        current.repo = info.repo;
        current.branches = info.branches;
        return true;
      }
      const carried = projectSnapshot(this.studio.snapshot);
      const hasDraft = repositoryChanges(current.baseline, carried).length > 0;
      const target = await this.load(
        info,
        current.branch,
        current.folder,
        hasDraft,
      );
      if (!hasDraft) {
        this.install(target);
        return true;
      }
      // Keep any pre-existing signed-in draft. The anonymous draft remains available in this browser.
      target.baseline = current.baseline;
      target.base = current.base;
      await this.carryDraft(target);
      return true;
    });
  }

  async open(request) {
    return this.operate(async () => {
      if (this.studio.running)
        throw new LocalizedError(
          "Stop the assistant before switching projects",
        );
      const previous = this.studio.document;
      await this.studio.save();
      const folder = projectFolder(request.folder);
      const info = await this.describe(request.url);
      const branch = request.branch || info.repo.defaultBranch;
      const target = await this.load(info, branch, folder);
      const runtime = await json("/v1/ai/studio-runtime").catch(() => ({}));
      await this.studio.save();
      if (this.studio.document !== previous)
        throw new LocalizedError("A different project is open");
      target.runtime = runtime || {};
      this.openForm = null;
      this.install(target);
      return true;
    });
  }

  async load({ repo, branches }, branch, folder, ignoreDraft = false) {
    const identity = this.provider.identity();
    const key = JSON.stringify([identity, repo.id, branch, folder]);
    const drafts = await this.drafts.list(key);
    const draft = ignoreDraft ? undefined : drafts[0];
    const head = await this.provider.head(repo, branch);
    const revision = draft?.base ?? head;
    const baseline = draft
      ? projectSnapshot(draft.baseline)
      : await this.provider.snapshot(repo, head, folder);
    return {
      repo,
      branches,
      branch,
      folder,
      identity,
      key,
      head,
      baseline,
      base: revision,
      initial: draft?.snapshot ?? baseline,
      handle:
        draft ??
        (ignoreDraft && drafts.length
          ? { id: `${key}:${crypto.randomUUID()}`, stamp: null }
          : null),
      queue: Promise.resolve(),
      runtime: this.current?.runtime ?? {},
    };
  }

  install(target, snapshot = target.initial) {
    this.studio.install(
      {
        id: target.key,
        title: snapshot.title,
        revision: target.base,
      },
      snapshot,
      target,
    );
  }

  async saveSnapshot(current, snapshot) {
    const next = projectSnapshot(snapshot);
    const dirty = repositoryChanges(current.baseline, next).length > 0;
    try {
      current.handle = await this.drafts.save(
        current.key,
        current.handle,
        dirty
          ? { base: current.base, baseline: current.baseline, snapshot: next }
          : null,
      );
    } catch {
      throw new LocalizedError(
        "Could not save this browser draft. Keep this page open and try again",
      );
    }
  }

  save(document = this.studio.document) {
    const current = this.current;
    if (!document || !current) return Promise.resolve();
    current.queue = current.queue
      .catch(() => {})
      .then(async () => {
        if (
          this.studio.document !== document ||
          this.current !== current ||
          this.studio.savedGeneration === document.generation
        )
          return;
        const generation = document.generation;
        try {
          await this.saveSnapshot(current, document.snapshot);
        } catch (error) {
          if (this.current === current && this.studio.document === document) {
            this.studio.status = "draft-error";
            this.studio.emit();
          }
          throw error;
        }
        if (this.current === current && this.studio.document === document) {
          this.studio.savedGeneration = generation;
          this.studio.collab?.saved();
          this.studio.status =
            this.studio.savedGeneration === document.generation
              ? "saved"
              : "saving";
          this.studio.emit();
        }
      });
    return current.queue.then(() => {
      if (
        this.current === current &&
        this.studio.document === document &&
        this.studio.savedGeneration !== document.generation
      )
        return this.save(document);
    });
  }

  async carryDraft(target) {
    const document = this.studio.document;
    for (;;) {
      await this.studio.save();
      const generation = document.generation;
      const snapshot = projectSnapshot(document.snapshot);
      await this.saveSnapshot(target, snapshot);
      if (this.studio.document !== document)
        throw new LocalizedError("A different project is open");
      if (generation === document.generation) {
        this.install(target, snapshot);
        return;
      }
    }
  }

  switchBranch(branch) {
    return this.operate(async () => {
      const current = this.current;
      if (!current || branch === current.branch) return false;
      await this.studio.save();
      const target = await this.load(current, branch, current.folder);
      await this.studio.save();
      this.install(target);
      return true;
    });
  }

  async createBranch(name, keepDraft) {
    return this.operate(async () => {
      const current = this.requireWriter();
      await this.studio.save();
      const branch = name.trim();
      await this.provider.createBranch(current.repo, branch, current.base);
      const branches = [...new Set([...current.branches, branch])];
      current.branches = branches;
      const target = await this.load(
        { repo: current.repo, branches },
        branch,
        current.folder,
      );
      await this.studio.save();
      if (keepDraft) {
        if (target.handle)
          throw new LocalizedError("This branch already has a browser draft");
        target.baseline = current.baseline;
        target.base = current.base;
        await this.carryDraft(target);
      } else this.install(target);
      return true;
    });
  }

  async discardDraft() {
    return this.operate(async () => {
      const current = this.current;
      await this.studio.save();
      const target = await this.load(
        current,
        current.branch,
        current.folder,
        true,
      );
      await this.drafts.save(current.key, current.handle, null);
      target.handle = null;
      this.install(target);
      return true;
    });
  }

  async backups() {
    return this.current ? this.drafts.list(this.current.key) : [];
  }

  async restoreDraft(id) {
    return this.operate(async () => {
      const current = this.current;
      await this.studio.save();
      const draft = (await this.backups()).find((value) => value.id === id);
      if (!draft) throw new LocalizedError("This browser draft is unavailable");
      this.install(
        {
          ...current,
          base: draft.base,
          baseline: draft.baseline,
          handle: draft,
          queue: Promise.resolve(),
        },
        draft.snapshot,
      );
      return true;
    });
  }

  requireWriter() {
    if (!this.writable)
      throw new LocalizedError("Connect to GitHub with write access");
    return this.current;
  }

  async commit(message, review) {
    return this.operate(async () => {
      const current = this.requireWriter();
      const document = this.studio.document;
      await this.studio.save();
      const snapshot = projectSnapshot(document.snapshot);
      const changes = repositoryChanges(current.baseline, snapshot);
      if (JSON.stringify(changes) !== JSON.stringify(review))
        throw new LocalizedError(
          "The changes have updated. Review the current files before committing",
        );
      if (!changes.length || !message.trim())
        throw new LocalizedError(
          "A commit needs reviewed changes and a message",
        );
      const head = await this.provider.head(current.repo, current.branch);
      const expected = current.base;
      let revision;
      if (head !== expected) {
        current.head = head;
        revision = await this.reconcileCommit(
          current,
          head,
          snapshot,
          changes,
          message,
        );
        if (!revision)
          throw new LocalizedError(
            "The branch changed on GitHub. Keep this draft or move it to a new branch",
          );
      } else {
        try {
          revision = await this.provider.commit(
            current.repo,
            current.branch,
            expected,
            message,
            changes,
            current.folder,
          );
        } catch (error) {
          if (!(error.status === 0 || error.status >= 500)) throw error;
          const actual = await this.provider
            .head(current.repo, current.branch)
            .catch(() => null);
          if (actual && actual !== expected)
            revision = await this.reconcileCommit(
              current,
              actual,
              snapshot,
              changes,
              message,
            ).catch(() => null);
          if (!revision) throw error;
        }
      }
      await this.studio.save();
      current.head = current.base = revision;
      current.baseline = snapshot;
      current.lastCommit = revision;
      this.studio.workspace.revision = revision;
      this.studio.savedGeneration = -1;
      await this.save(document);
      return true;
    });
  }

  async reconcileCommit(current, head, snapshot, changes, message) {
    const info = await this.provider.commitInfo(current.repo, head);
    if (
      info.parents?.length !== 1 ||
      info.parents[0].sha !== current.base ||
      info.message.trim() !== message.trim()
    )
      return null;
    const remote = await this.provider.snapshot(
      current.repo,
      head,
      current.folder,
    );
    const observed = repositoryChanges(current.baseline, remote);
    return JSON.stringify(observed) === JSON.stringify(changes) &&
      !repositoryChanges(snapshot, remote).length
      ? head
      : null;
  }

  async pullRequest(base, title, description) {
    return this.operate(async () => {
      const current = this.requireWriter();
      await this.studio.save();
      if (
        !current.branches.includes(base) ||
        base === current.branch ||
        !title.trim()
      )
        throw new LocalizedError(
          "Choose a different base branch and enter a pull request title",
        );
      current.pullRequest = await this.provider.pullRequest(
        current.repo,
        current.branch,
        base,
        title.trim(),
        description.trim(),
      );
      return current.pullRequest;
    });
  }
}
