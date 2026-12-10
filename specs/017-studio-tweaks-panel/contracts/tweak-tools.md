# Agent tools

All tools act on the opened desktop project. Errors name the failing control and reason.

| Tool | Read only | Arguments | Result |
| --- | --- | --- | --- |
| `editor.tweaks.list` | yes | none | groups with file name, title, scene and controls: the stored definition plus `state`, `value` and `matches` |
| `editor.tweaks.save` | no | `name`, `title`, `scene`, `controls` | stored group and the number of matches of each control |
| `editor.tweaks.remove` | no | `name` | removed file name |

`save` creates or replaces one group. It ignores the `matches`, `state`, `value` and `problem` keys that `list` adds to a control. It rejects the whole request, writing nothing, when any control fails validation, names an unknown field or matches no object. Component names may be given short; the stored form is the scene's type identifier. No tool changes scene values.

## Who can call them

The three tools are registered on Studio's MCP server, so external agents connected to Studio get them.

Ada AI is offered only the tools of the versioned tool contract that the Ada Cloud server pins, and the tweak tools are not part of it. Ada AI creates and changes the same files through its file tools: desktop Studio allows `Tweaks/*.tweak`, applies the same validation as `save` before writing, and marks the tab for new content. The contract has no desktop delete action, so patching a tweak file to `controls: []` removes the group: a group without controls does not exist. Offering the dedicated tools to Ada AI needs a server contract change.
