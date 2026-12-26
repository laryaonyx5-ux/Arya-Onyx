# MobileGlues ARM64 integration

Arya-Onyx builds the MobileGlues native renderer from source for `arm64-v8a`.
The build is pinned to MobileGL-Dev/MobileGlues commit
`e341beb88fea57e9e4153d36efa0ba1333f77dc0` (MobileGlues 2.0.1 core).

That upstream revision contains the token-aware GLSL uniform-default parser.
The previous parser searched for the text `uniform` without checking token
boundaries, which could corrupt identifiers such as
`_uniform_instance_00_03` and cause Minecraft's core terrain shaders to fail.

The ARM64 build also applies `patches/mobileglues/mc26x-output-arrays.patch`.
It rewrites dynamically indexed fragment-output arrays into scalar outputs
with constant locations, a compatibility path for Minecraft 26.x terrain
shaders on mobile GLES drivers. The build checks that the patch applies to the
pinned source and stops if it does not, rather than producing an APK without it.

Arya-Onyx also applies `patches/mobileglues/mc26x-output-arrays.patch`. It
rewrites fragment output arrays into scalar outputs so mobile GLES drivers do
not have to accept runtime indexing of fragment outputs. This is an experimental
compatibility patch and must be validated on the target Mali-G57 device. The
transformation is adapted from the LGPL-2.1 community patch by
[Dap-boss](https://github.com/Dap-boss/MobileGlues-MC26.3-patch), adjusted to
the pinned MobileGlues 2.0.1 source layout; it is not an official upstream fix.

The build script places the generated `libmobileglues.so` in
`app_pojavlauncher/src/main/jniLibs/arm64-v8a`. The launcher already checks
for that library before listing MobileGlues as a compatible renderer.

## Build and test

Run the **Arya-Onyx Android test build** workflow manually from the Actions tab.
It builds the native renderer first, then creates a debug APK and uploads it as
the `Arya-Onyx-debug-arm64` artifact.

This workflow does not modify the original `main` branch. It only builds the
`Arya-Onyx` branch.

MobileGlues is licensed under LGPL-2.1-only. Its source remains available at
https://github.com/MobileGL-Dev/MobileGlues. The pinned source revision and
build procedure are recorded here for reproducibility.
