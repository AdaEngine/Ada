import assert from "node:assert/strict";
import { test } from "node:test";

import { playgroundRoute, safeContinuation } from "../src/routes.js";

test("repository README links keep the complete branch and project folder in the fragment", () => {
  const link =
    "/projects#repo=https%3A%2F%2Fgithub.com%2Fexample%2Forbit&branch=scene%2Ftest&folder=games%2Forbit";
  const route = playgroundRoute(link);
  assert.equal(route.view, "repository");
  assert.deepEqual(route.repository, {
    url: "https://github.com/example/orbit",
    branch: "scene/test",
    folder: "games/orbit",
  });
  assert.equal(route.href, link);
  assert.equal(safeContinuation(link), null);
});
