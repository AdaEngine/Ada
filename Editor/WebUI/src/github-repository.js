import { validPath, validate, metadata } from "./documents.js";
import { LocalizedError } from "./localization.js";
import { bytes } from "./platform.js";

const origin = "https://api.github.com";
const checksum = /^[a-f0-9]{40}$/;
const segment = /^[A-Za-z0-9_.-]+$/;
const projectLimit = 64 * 1024 * 1024;

export function repositoryAddress(value) {
  let url;
  try {
    url = new URL(value.trim());
  } catch {
    throw new LocalizedError("Enter a GitHub repository URL");
  }
  const route = url.pathname.replace(/\/$/, "").split("/").slice(1);
  const [owner, rawName] = route;
  const name = rawName?.replace(/\.git$/, "");
  if (
    url.origin !== "https://github.com" ||
    url.username ||
    url.password ||
    url.search ||
    url.hash ||
    route.length !== 2 ||
    ![owner, name].every(
      (item) => item && segment.test(item) && ![".", ".."].includes(item),
    )
  )
    throw new LocalizedError("Enter a GitHub repository URL");
  return { owner, name, url: `https://github.com/${owner}/${name}` };
}

export function projectFolder(value = "") {
  const cleaned = value.trim().replace(/\/$/, "");
  if (
    cleaned &&
    (cleaned.length > 400 ||
      !cleaned
        .split("/")
        .every((item) => segment.test(item) && item !== "." && item !== ".."))
  )
    throw new LocalizedError(
      "Enter a project folder relative to the repository",
    );
  return cleaned;
}

function branchName(value) {
  if (
    typeof value !== "string" ||
    !value ||
    value.length > 255 ||
    value.includes("..") ||
    value.includes("@{") ||
    value === "@" ||
    value.endsWith(".") ||
    /[\s\x00-\x20\x7f~^:?*\[\\]/.test(value) ||
    value
      .split("/")
      .some((part) => !part || part.startsWith(".") || part.endsWith(".lock"))
  )
    throw new LocalizedError("Enter a valid branch name");
  return value;
}

function sha(value) {
  if (!checksum.test(value ?? ""))
    throw new LocalizedError("GitHub returned an invalid revision");
  return value;
}

function providerError(status, limited = false) {
  let error;
  if (status === 401) error = new LocalizedError("Connect to GitHub again");
  else if (status === 429 || limited)
    error = new LocalizedError(
      "GitHub API limit reached. Sign in or try again later",
    );
  else if (status === 403)
    error = new LocalizedError(
      "GitHub denied this action. Check access and branch rules",
    );
  else if (status === 404)
    error = new LocalizedError(
      "GitHub could not find this repository, branch or project folder",
    );
  else if (status === 409 || status === 422)
    error = new LocalizedError(
      "GitHub rejected the change. Check the branch and repository rules",
    );
  else error = new LocalizedError("GitHub is unavailable. Try again");
  error.status = status;
  return error;
}

export class GitHubRepository {
  constructor({
    fetcher = (...args) => fetch(...args),
    access = () => null,
  } = {}) {
    this.fetcher = fetcher;
    this.access = access;
  }

  identity() {
    return this.access()?.identity ?? null;
  }

  async api(path, { method = "GET", body, signal } = {}) {
    if (!/^\/(repos\/|graphql$|user$)/.test(path))
      throw new LocalizedError("Invalid API address");
    const access = this.access();
    let response;
    try {
      response = await this.fetcher(origin + path, {
        method,
        signal,
        credentials: "omit",
        redirect: "error",
        cache: "no-store",
        referrerPolicy: "no-referrer",
        headers: {
          Accept: "application/vnd.github+json",
          "X-GitHub-Api-Version": "2022-11-28",
          ...(body ? { "Content-Type": "application/json" } : {}),
          ...(access ? { Authorization: `Bearer ${access.token}` } : {}),
        },
        ...(body ? { body: JSON.stringify(body) } : {}),
      });
    } catch (error) {
      if (signal?.aborted) throw error;
      throw providerError(0);
    }
    if (!response.ok)
      throw providerError(
        response.status,
        response.status === 403 &&
          response.headers.get("x-ratelimit-remaining") === "0",
      );
    try {
      return await response.json();
    } catch {
      throw providerError(0);
    }
  }

  path(repo) {
    return `/repos/${repo.owner}/${repo.name}`;
  }

  async describe(value, signal) {
    const address = repositoryAddress(value);
    const info = await this.api(this.path(address), { signal });
    const [owner, name] = (info.full_name || "").split("/");
    const canonical = repositoryAddress(
      `https://github.com/${owner ?? ""}/${name ?? ""}`,
    );
    if (!Number.isSafeInteger(info.id))
      throw new LocalizedError("GitHub returned an invalid repository");
    return {
      ...canonical,
      id: info.id,
      defaultBranch: branchName(info.default_branch),
      private: !!info.private,
      writable: !!this.identity() && info.permissions?.push === true,
    };
  }

  async branches(repo, signal) {
    const names = [];
    for (let page = 1; page <= 50; page += 1) {
      const current = await this.api(
        `${this.path(repo)}/branches?per_page=100&page=${page}`,
        { signal },
      );
      if (!Array.isArray(current)) throw providerError(0);
      names.push(...current.map((item) => branchName(item.name)));
      if (current.length < 100) return [...new Set(names)];
    }
    throw new LocalizedError("This repository has too many branches to list");
  }

  async head(repo, branch, signal) {
    const path = branchName(branch)
      .split("/")
      .map(encodeURIComponent)
      .join("/");
    const value = await this.api(`${this.path(repo)}/git/ref/heads/${path}`, {
      signal,
    });
    return sha(value.object?.sha);
  }

  async commitInfo(repo, revision, signal) {
    return this.api(`${this.path(repo)}/git/commits/${sha(revision)}`, {
      signal,
    });
  }

  async tree(repo, tree, signal) {
    const data = await this.api(`${this.path(repo)}/git/trees/${sha(tree)}`, {
      signal,
    });
    if (data.truncated || !Array.isArray(data.tree))
      throw new LocalizedError("GitHub returned an incomplete file tree");
    return data.tree;
  }

  async snapshot(repo, revision, folder, signal) {
    const commit = await this.commitInfo(repo, revision, signal);
    let root = sha(commit.tree?.sha);
    if (folder) {
      for (const part of projectFolder(folder).split("/")) {
        const children = await this.tree(repo, root, signal);
        const child = children.find(
          (entry) => entry.type === "tree" && entry.path === part,
        );
        if (!child)
          throw new LocalizedError(
            "The project folder was not found on this branch",
          );
        root = sha(child.sha);
      }
    }
    const manifest = ".ada/project.json";
    const choices = [];
    const pending = [{ prefix: "", root }];
    let size = 0;
    for (let index = 0; index < pending.length; index += 1) {
      if (index >= 1024)
        throw new LocalizedError(
          "The repository project exceeds Playground's limits",
        );
      const item = pending[index];
      for (const entry of await this.tree(repo, item.root, signal)) {
        const name = entry.path;
        if (
          typeof name !== "string" ||
          !segment.test(name) ||
          name === "." ||
          name === ".."
        )
          continue;
        const path = item.prefix + name;
        const directory = path.split("/")[0];
        const allowed = [".ada", "Sources", "Assets", "Docs", "Tests"].includes(
          directory,
        );
        const relevant =
          allowed &&
          (!path.startsWith(".ada/") ||
            path === ".ada/skills" ||
            path.startsWith(".ada/skills/") ||
            path === manifest);
        if (entry.type === "tree" && relevant) {
          if (path.length <= 512)
            pending.push({ prefix: path + "/", root: sha(entry.sha) });
          continue;
        }
        if (
          !validPath(path) &&
          !((entry.type === "commit" || entry.mode === "120000") && relevant)
        )
          continue;
        if (entry.type !== "blob" || !["100644", "100755"].includes(entry.mode))
          throw new LocalizedError(
            "Playground cannot load this repository file: {0}",
            path,
          );
        if (
          !Number.isSafeInteger(entry.size) ||
          entry.size < 0 ||
          entry.size > 16 * 1024 * 1024 ||
          (path === manifest && entry.size > 256 * 1024) ||
          (path.startsWith("Sources/") && entry.size > 512 * 1024)
        )
          throw new LocalizedError("Invalid file: {0}", path);
        size += entry.size;
        if (size > projectLimit || choices.length >= 512)
          throw new LocalizedError(
            "The repository project exceeds Playground's limits",
          );
        choices.push({ path, sha: sha(entry.sha), size: entry.size });
      }
    }
    if (!choices.some(({ path }) => path === manifest))
      throw new LocalizedError(
        "The selected folder has no Ada Studio project manifest",
      );
    const files = [];
    for (let index = 0; index < choices.length; index += 6) {
      files.push(
        ...(await Promise.all(
          choices.slice(index, index + 6).map(async (item) => {
            const blob = await this.api(
              `${this.path(repo)}/git/blobs/${item.sha}`,
              { signal },
            );
            if (
              blob.encoding !== "base64" ||
              blob.size !== item.size ||
              typeof blob.content !== "string" ||
              blob.content.length > Math.ceil(item.size / 3) * 5 + 16
            )
              throw new LocalizedError("Invalid file: {0}", item.path);
            const data = blob.content.replace(/\s/g, "");
            const binary = bytes(data);
            if (binary.length !== item.size)
              throw new LocalizedError("Invalid file: {0}", item.path);
            if (
              binary.length <= 4096 &&
              new TextDecoder()
                .decode(binary)
                .startsWith("version https://git-lfs.github.com/spec/v1")
            )
              throw new LocalizedError(
                "Git LFS files are not supported in Playground: {0}",
                item.path,
              );
            return { path: item.path, data };
          }),
        )),
      );
    }
    const snapshot = {
      formatVersion: 1,
      title: repo.name,
      files,
      messages: [],
    };
    const project = metadata(snapshot)?.project;
    const title = project?.displayName || project?.name;
    if (typeof title === "string" && title.trim()) snapshot.title = title;
    validate(snapshot);
    return snapshot;
  }

  async createBranch(repo, name, revision) {
    const ref = `refs/heads/${branchName(name)}`;
    try {
      await this.api(`${this.path(repo)}/git/refs`, {
        method: "POST",
        body: { ref, sha: sha(revision) },
      });
    } catch (error) {
      if (!(error.status === 0 || error.status >= 500)) throw error;
      if ((await this.head(repo, name).catch(() => null)) !== revision)
        throw error;
    }
  }

  async commit(repo, branch, expected, message, changes, folder) {
    const at = (path) => (folder ? `${folder}/${path}` : path);
    const variables = {
      input: {
        branch: {
          repositoryNameWithOwner: `${repo.owner}/${repo.name}`,
          branchName: branchName(branch),
        },
        expectedHeadOid: sha(expected),
        message: { headline: message },
        fileChanges: {
          additions: changes
            .filter((change) => change.kind !== "deleted")
            .map(({ path, data }) => ({ path: at(path), contents: data })),
          deletions: changes
            .filter((change) => change.kind === "deleted")
            .map(({ path }) => ({ path: at(path) })),
        },
      },
    };
    const result = await this.api("/graphql", {
      method: "POST",
      body: {
        query:
          "mutation Commit($input: CreateCommitOnBranchInput!) { createCommitOnBranch(input: $input) { commit { oid } } }",
        variables,
      },
    });
    const revision = result.data?.createCommitOnBranch?.commit?.oid;
    if (revision) return sha(revision);
    if ((await this.head(repo, branch).catch(() => null)) !== expected)
      throw new LocalizedError(
        "The branch changed on GitHub. Keep this draft or move it to a new branch",
      );
    throw providerError(422);
  }

  async pullRequest(repo, branch, base, title, description) {
    branchName(branch);
    branchName(base);
    const query = new URLSearchParams({
      state: "open",
      head: `${repo.owner}:${branch}`,
      base,
    });
    const endpoint = `${this.path(repo)}/pulls`;
    const existing = async () => {
      const list = await this.api(`${endpoint}?${query}`);
      return list.find(
        (pr) =>
          pr.head?.repo?.id === repo.id &&
          pr.head?.ref === branch &&
          pr.base?.ref === base,
      );
    };
    let pr = await existing();
    if (!pr) {
      try {
        pr = await this.api(endpoint, {
          method: "POST",
          body: { head: branch, base, title, body: description, draft: true },
        });
      } catch (error) {
        pr = await existing().catch(() => null);
        if (!pr) throw error;
      }
    }
    if (!Number.isSafeInteger(pr.number) || pr.number <= 0)
      throw providerError(0);
    return { number: pr.number, url: `${repo.url}/pull/${pr.number}` };
  }
}
