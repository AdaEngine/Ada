import { readFile } from "node:fs/promises";
import { createHash } from "node:crypto";
import {
  norm,
  quatAxis,
  quatInverse,
  quatMul,
  rotate,
} from "../../../Plugins/AdaWebExportPlugin/Runtime/studio-editor-math.js";

const mannequin = new URL(
  "../../Sources/AdaEditor/Assets/StarterHumanoid/",
  import.meta.url,
);

function relaxedMannequin(model) {
  const jsonEnd = 20 + model.readUInt32LE(12);
  const gltf = JSON.parse(model.toString("utf8", 20, jsonEnd));
  const parents = new Map(
    gltf.nodes.flatMap((node) =>
      (node.children ?? []).map((child) => [child, node]),
    ),
  );
  const identity = [0, 0, 0, 1];
  const rotation = (node) =>
    node
      ? quatMul(
          rotation(parents.get(gltf.nodes.indexOf(node))),
          norm(node.rotation ?? identity),
        )
      : identity;
  for (const name of ["upperarm_l", "upperarm_r"]) {
    const index = gltf.nodes.findIndex((node) => node.name === name);
    const shoulder = gltf.nodes[index];
    if (!shoulder?.children?.length)
      throw new Error(`The starter mannequin is missing ${name}`);
    const parent = rotation(parents.get(index));
    const arm = gltf.nodes[shoulder.children[0]].translation;
    const side = Math.sign(rotate(rotation(shoulder), arm)[0]);
    const down = quatAxis([0, 0, 1], (-side * 70 * Math.PI) / 180);
    shoulder.rotation = norm(
      quatMul(
        quatMul(quatMul(quatInverse(parent), down), parent),
        shoulder.rotation,
      ),
    );
  }
  // Preserve the skin's original inverse binds and all binary mesh data.
  const json = Buffer.from(JSON.stringify(gltf), "utf8");
  const padding = Buffer.alloc((4 - (json.length % 4)) % 4, 0x20);
  const glb = Buffer.concat([
    model.subarray(0, 20),
    json,
    padding,
    model.subarray(jsonEnd),
  ]);
  glb.writeUInt32LE(glb.length, 8);
  glb.writeUInt32LE(json.length + padding.length, 12);
  return glb;
}

export async function starterAssets() {
  const [model, notice, controller] = await Promise.all([
    readFile(
      new URL("../assets/starter/MannequinLocomotion.glb", import.meta.url),
    ),
    readFile(new URL("NOTICE.txt", mannequin), "utf8"),
    readFile(new URL("../assets/starter/ThirdPerson.ada", import.meta.url)),
  ]);
  const projectModel = relaxedMannequin(model);
  const projectNotice =
    notice.split("Bundled SHA-256:")[0] +
    `Playground model SHA-256: ${createHash("sha256").update(projectModel).digest("hex")}\n\n` +
    "The Playground model retains Idle_Loop, Walk_Loop, Jog_Fwd_Loop and Jump_Loop " +
    "from the in-place source. Other clips and their unused buffers were removed. " +
    "The resting shoulders are lowered. The mesh, skin and inverse binds are preserved.\n";
  return [
    {
      path: "Assets/Characters/Mannequin.glb",
      data: projectModel.toString("base64"),
    },
    {
      path: "Docs/StarterHumanoid.txt",
      data: Buffer.from(projectNotice).toString("base64"),
    },
    { path: "Sources/ThirdPerson.ada", data: controller.toString("base64") },
  ];
}
