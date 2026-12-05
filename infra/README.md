# Pokémon FireRed development environment

This directory contains development infrastructure only. It does not contain gameplay changes and does not modify tracked game source files or a ROM.

## Included environment

The Docker image in `.devcontainer/Dockerfile` provides:

- Native build tools: GCC, G++, Make, Git, Perl and libpng.
- ARM7TDMI/GBA toolchain: `gcc-arm-none-eabi`, ARM binutils and Newlib.
- Multi-architecture GDB for debugging workflows that expose a GDB remote target.
- Python analysis/test packages: pytest, Hypothesis, Capstone, pyelftools, Construct, Unicorn, LIEF and Pillow.

The analysis dependencies are described in `infra/python/requirements-analysis.txt`.

## Build the environment

From the repository root:

```bash
docker build -f .devcontainer/Dockerfile -t pokefirered-dev .
docker run --rm -it -v "$PWD:/workspace" -w /workspace pokefirered-dev
```

Inside the container:

```bash
infra/scripts/bootstrap-agbcc.sh
infra/scripts/check-environment.sh --require-agbcc
make -j2 firered_rev1
make -j2 firered_rev1_modern
```

The `bootstrap-agbcc.sh` script checks out the pinned upstream `pret/agbcc` commit `da598c1d918402c42c0c0d7128ba14567f3175e9`, builds it, and installs its generated binaries under `tools/agbcc`. That directory is ignored by Git in this repository. The temporary upstream checkout is removed when the script exits.

Use `infra/scripts/check-environment.sh --build-tools` to compile the repository's native helper tools after checking the environment.

## GitHub Actions validation

The `Infrastructure validation` workflow builds the container, installs the pinned agbcc toolchain, checks the environment, and compiles FireRed Rev. 1 in both modern-GCC and agbcc modes. It runs with read-only repository permissions.

This is a build/toolchain check, not proof that battle mechanics are correct. A successful compilation does not validate damage formulas, ability triggers, move effects, save behavior, or gameplay balance.

## Emulator and reverse-engineering tools

mGBA and Ghidra are intentionally not installed in this headless build image:

- **mGBA** is a separate emulator/debugging layer. Its upstream project documents command-line debugging and GDB remote support. Use a desktop build for interactive debugging, or the My Boy! emulator for manual device-side ROM testing. The current environment workflow does not automate button input or inspect battle state inside an emulator.
- **Ghidra** is a separate reverse-engineering application. It supports both GUI analysis and the `analyzeHeadless` command-line analyzer. Install it separately when disassembly/decompilation of ROM or ELF binaries is needed; follow the requirements for the chosen Ghidra release.

References:
- agbcc: https://github.com/pret/agbcc
- mGBA: https://github.com/mgba-emu/mgba
- Ghidra headless analyzer: https://github.com/NationalSecurityAgency/ghidra/blob/master/Ghidra/RuntimeScripts/support/analyzeHeadlessREADME.md
- Ghidra getting started: https://github.com/NationalSecurityAgency/ghidra/blob/master/GhidraDocs/GettingStarted.md

## Limits and safety

- The Docker image is reproducible at the OS-package level, but Ubuntu package repositories and the bounded Python dependency ranges may publish newer compatible versions over time.
- The agbcc source commit is pinned. To update it, change `AGBCC_COMMIT` in the bootstrap script deliberately and validate both build modes.
- Generated ROMs, object files, build directories and the locally installed `tools/agbcc` are build outputs; they are not committed by this infrastructure workflow.
- Do not treat this workflow as a replacement for independent in-game test cases, known-answer damage calculations, regression tests, or checksum comparisons.
