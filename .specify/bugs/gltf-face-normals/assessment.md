# A valid non-indexed triangle mesh without normals cannot render in Vulkan

- **Result**: in-contract

A glTF triangle list with UV and skin data and no NORMAL accessor loads successfully. On a rendered scene the GPU rejects the vertex layout required by the material. The engine submits all meshes, yet only the clear color reaches the render target. The Khronos Fox sample used by Bevy is a real-world reproducer.

The existing triangle import should supply finite face normals for non-indexed triangle lists that omit the optional accessor. Retain the input winding, all other attributes, indices and explicitly stored normals. No new API or change to the format. Test with an in-memory-generated glTF fixture on the headless device and check the rendered Fox scene on Vulkan.
