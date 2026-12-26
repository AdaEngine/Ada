import { file, scene } from "./documents.js";
import { decode } from "./platform.js";
import { LocalizedError } from "./localization.js";
import { proposalCurrent } from "./agent-work.js";
import { validateSceneOperation } from "./scene-operation-schema.js";

const invalid = () => new LocalizedError("Invalid project transaction");

export function teamInput(studio, plan) {
  if (!proposalCurrent(studio, plan) || studio.collab?.role)
    throw new LocalizedError("Project changed");
  const entities = new Map(
    scene(studio.snapshot).entities.map((entity) => [entity.id, entity]),
  );
  const workers = plan.team.map(({ role, task, targets }) => ({
    role,
    task,
    scope: targets,
    context: targets.map((target) => {
      if (role === "scene") return entities.get(target);
      const source = file(studio.snapshot, target);
      return { path: target, content: source ? decode(source.data) : null };
    }),
  }));
  if (new TextEncoder().encode(JSON.stringify(workers)).length > 96_000)
    throw new LocalizedError("The provider response is too large");
  return workers;
}

const scopedSceneOperations = new Set([
  "renameEntity",
  "setEntityEnabled",
  "addComponent",
  "setComponent",
  "removeComponent",
]);

export function mergeTeam(studio, plan, proposals) {
  if (!proposalCurrent(studio, plan))
    throw new LocalizedError("Project changed");
  if (!Array.isArray(proposals) || proposals.length !== plan.team.length)
    throw invalid();
  const files = [];
  const operations = [];
  const usedRoles = new Set();
  const usedTargets = new Set();
  for (const result of proposals) {
    const worker = plan.team.find(
      (candidate) => candidate.role === result?.role,
    );
    if (
      !worker ||
      usedRoles.has(worker.role) ||
      !Array.isArray(result.files) ||
      !Array.isArray(result.operations) ||
      result.files.length > 6 ||
      result.operations.length > 24
    )
      throw invalid();
    usedRoles.add(worker.role);
    if (worker.role === "code") {
      if (result.operations.length) throw invalid();
      for (const entry of result.files) {
        if (
          !entry ||
          !worker.targets.includes(entry.path) ||
          typeof entry.content !== "string" ||
          entry.content.length > 32_000 ||
          usedTargets.has(entry.path.toLowerCase())
        )
          throw invalid();
        usedTargets.add(entry.path.toLowerCase());
        files.push({ path: entry.path, content: entry.content });
      }
    } else {
      if (result.files.length) throw invalid();
      for (const operation of result.operations) {
        if (
          !operation ||
          !scopedSceneOperations.has(operation.op) ||
          !worker.targets.includes(operation.entityID)
        )
          throw invalid();
        validateSceneOperation(operation, operations.length);
        const key = JSON.stringify([
          operation.entityID,
          operation.typeName || operation.op,
        ]);
        if (usedTargets.has(key)) throw invalid();
        usedTargets.add(key);
        operations.push(operation);
      }
    }
  }
  if (!files.length && !operations.length) throw invalid();
  return {
    files,
    operations,
    expectedGeneration: studio.document.contentGeneration,
  };
}
