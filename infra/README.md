# Pokémon FireRed development environment

This directory contains development infrastructure only. It does not contain gameplay changes and does not modify tracked game source files or a ROM.

## Included environment

The Docker image in `.devcontainer/Dockerfile` provides:

- Native build tools: GCC, G++, Make, Git, Perl and libpng.
- ARM7TDMI/GBA toolchain: `gcc-arm-none-eabi`, ARM binutils and Newlib.
- Multi-architecture GDB and the mGBA SDL frontend for remote-debug smoke tests.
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

## ROM validation

`infra/scripts/verify_rom.py` performs structural checks on a generated GBA ROM:

- The header is present and readable.
- The title is `POKEMON FIRE` and the game code is `BPRE` for this FireRed build.
- The software revision byte at header offset `0xBC` is `1`, as expected for FireRed Rev. 1.
- The fixed GBA header byte and complement checksum are valid.
- SHA-1 and SHA-256 are calculated and recorded.

Example:

```bash
python3 infra/scripts/verify_rom.py pokefirered_rev1_modern.gba --expected-revision 1 --json-output build/rom-validation/modern.json
```

The software revision is distinct from the GBA header complement checksum: the checksum detects corruption in the header, while the revision byte helps distinguish Rev. 1 from a different release revision.

## Emulator startup and debugger smoke test

The container installs Ubuntu 24.04's `mgba-sdl` package (mGBA 0.10.2 in Ubuntu Noble). Its SDL frontend is available at `/usr/games/mgba`. The infrastructure smoke test runs it with SDL's dummy video/audio drivers, starts the GDB remote stub, connects with `gdb-multiarch`, reads ARM registers, and shuts the emulator down. For the modern build, it also loads the matching ELF with debug information and confirms that GDB resolves `CalculateBaseDamage`, `gBattleMoveDamage`, `gBattleMons`, and `gBattleScripting`.

Run:

```bash
infra/scripts/smoke-mgba-gdb.sh pokefirered_rev1_modern.gba pokefirered_rev1_modern.elf
```

This proves that mGBA can load the ROM and expose a working remote debugger in the CI environment. It is **not** a gameplay test: it does not navigate menus, start a battle, select moves, inspect HP changes, or assert damage results.

mGBA's Lua API exposes frame stepping, key input, memory access, save states and screenshots. The Ubuntu 24.04 package is mGBA 0.10.2; its documented SDL command-line options include the GDB stub but do not document a command-line Lua script runner. The documented Lua workflow is launched from the emulator's Tools menu, and the scripting API does not establish a supported background/headless runner for this package. For this reason, the CI uses the GDB remote interface for a deterministic smoke test and does not claim headless Lua battle automation.

The existing user-side My Boy! workflow remains suitable for manual play testing on Android. Automated battle tests still need prepared test states, a reproducible input sequence, and known expected outcomes.

## GitHub Actions validation

The `Infrastructure validation` workflow:

1. Builds the development container.
2. Checks shell/Python syntax and runs infrastructure unit tests.
3. Installs the pinned agbcc toolchain.
4. Builds FireRed Rev. 1 in modern-GCC mode with debug information, and in agbcc mode.
5. Validates both ROM headers, including software revision byte `1`, and computes SHA-1/SHA-256.
6. Starts each ROM in mGBA and confirms a GDB remote session can inspect ARM registers.
7. Uploads both ROMs, their ELF/map outputs, and JSON validation reports as a GitHub Actions artifact for 90 days.

The workflow uses read-only repository permissions. A successful build, valid GBA header, and working debugger connection do **not** prove that battle mechanics, damage formulas, ability triggers, save behavior, or gameplay are correct.

## Reverse engineering

Ghidra is intentionally not installed in the main build image. It is a separate reverse-engineering application with GUI and `analyzeHeadless` modes. Ghidra 12.2's current getting-started documentation specifies a 64-bit Java 25 JDK; install it separately when ROM/ELF disassembly and decompilation are needed. This keeps the core compile/test image smaller and avoids mixing Java reverse-engineering dependencies with GBA toolchains.

References:

- pret/agbcc: https://github.com/pret/agbcc
- mGBA scripting API: https://mgba.io/docs/scripting.html
- mGBA command-line debugger and GDB remote support: https://manpages.ubuntu.com/manpages/noble/man6/mgba.6.html
- Ubuntu 24.04 mGBA SDL package: https://packages.ubuntu.com/noble/mgba-sdl
- GBA cartridge header layout: https://mgba-emu.github.io/gbatek/#gba-cartridge-header
- Ghidra headless analyzer: https://github.com/NationalSecurityAgency/ghidra/blob/master/Ghidra/RuntimeScripts/support/analyzeHeadlessREADME.md
- Ghidra getting started: https://github.com/NationalSecurityAgency/ghidra/blob/master/GhidraDocs/GettingStarted.md

## Limits and safety

- The Docker image uses the Ubuntu 24.04 package repositories and bounded Python dependency ranges; these are not a byte-for-byte immutable OS image. For exact long-term reproducibility, pin the base image digest and package versions after the first successful CI build.
- The agbcc source commit is pinned. To update it, change `AGBCC_COMMIT` in the bootstrap script deliberately and validate both build modes.
- Generated ROMs, object files, build directories and the locally installed `tools/agbcc` are build outputs; they are not committed by this infrastructure workflow.
- The GDB smoke test checks emulator startup and debugger reachability only. Do not treat it as a substitute for independent in-game test cases, known-answer damage calculations, regression tests, or manual compatibility checks on the My Boy! emulator.

## Static audit of move categories

`infra/scripts/audit_move_data.py` checks that each move entry in
`src/data/battle_moves.h` declares exactly one recognized category
(`MOVE_CATEGORY_PHYSICAL`, `MOVE_CATEGORY_SPECIAL`, or
`MOVE_CATEGORY_STATUS`). It also checks the expected known fields for
Tackle: 40 power, Normal type, physical category.

Run:

```bash
python3 infra/scripts/audit_move_data.py
pytest -q infra/tests
```

This audit confirms category-field completeness and a small set of explicit
invariants. It does not independently certify every move's Gen IX classification
against an external authoritative move database, and it does not execute the C
damage routine.


## Debug symbols and linker maps

The modern Rev. 1 build is compiled with `DINFO=1`. The workflow checks that `CalculateBaseDamage`, `gBattleMoveDamage`,
`gBattleMons`, and `gBattleScripting` exist in the ELF symbol table, then asks
GDB to load that ELF while connected to mGBA. Both build variants publish their `.elf`
and `.map` files alongside the ROM. The modern ELF contains compiler debug
information; the classic ELF is included for symbol-level inspection, but is
not guaranteed to include source-level debug line information.

This prepares the artifacts for a later runtime investigation. The current
smoke test does not reach a battle or capture the live values of
`gBattleMoveDamage`, `gBattleMons`, stat stages, or `gBattleScripting.dmgMultiplier`.

validação de push 2 em infra/ai-dev-environment 
