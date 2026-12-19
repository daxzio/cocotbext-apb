# AGENTS.md

Guidance for AI coding agents working in **cocotbext-apb**.

## What this project is

`cocotbext-apb` is a Python package providing **APB (AMBA Peripheral Bus) verification
IP for [cocotb](https://github.com/cocotb/cocotb)**. It ships bus signal wrappers, a
master driver, slave/RAM responders, a passive monitor, and address-map/memory
helpers used to build cocotb testbenches for APB-based RTL.

- PyPI name: `cocotbext-apb` — import path: `cocotbext.apb`
- Namespace package under `cocotbext/apb/`
- Runtime dependency: `cocotb` only
- License: MIT (headers embedded in source files; no root `LICENSE`)
- Version lives in `cocotbext/apb/version.py`

## Layout

```
cocotbext/apb/       # Library source (the only thing shipped)
tests/               # cocotb testbenches (primary) + pytest wrappers
  rtlflo/            # VENDORED Make/cocotb helper flow (synced from daxzio/rtlflo)
                     #   + local xsim_helper.mak shim (SIM=xsim)
  interfaces/        # Test-only helpers: clkrst.py (Clk/Reset/ClkReset), apb_driver.py
  rtl/               # Shared RTL tops
  xsim_make.py       # Driver behind `make sim SIM=xsim` (cocotb-vivado)
  vivado_env.py      # XSim environment setup shared by both XSim entry points
  test_vivado.py     # pytest target: one test per suite on XSim (`make vivado`)
assets/              # APB timing diagrams (.png) + AMBA spec PDFs
scripts/             # Pre-commit helper (copyright year updater)
pyuvm/               # Experimental PyUVM tests (NOT part of main flow)
repos/rtlflo/        # Local clone synced with tests/rtlflo via `make git_align`
setup.py / setup.cfg # Packaging + pytest/tox/flake8/coverage config
Makefile             # Test / lint / mypy / dist / release orchestration
.github/workflows/   # CI (lint, mypy, multi-sim matrix, PyPI release)
```

There is no `pyproject.toml`, `docs/`, or `examples/` dir. The `tests/` suites are the
canonical usage examples. Primary user docs are in `README.md`.

## Public API (`cocotbext/apb/__init__.py`)

- Buses: `ApbBus`, `Apb3Bus`, `Apb4Bus`, `Apb5Bus`, `Apb4Interface`
- Feature flag: `HAVE_COCOTBEXT_INTERFACE`
- VIPs: `ApbHost`, `ApbDevice`, `ApbRam`, `ApbMonitor` (all inherit `ApbBase`).
  Legacy subclasses `ApbMaster` (`ApbHost`) and `ApbSlave` (`ApbDevice`) remain
  importable from `cocotbext.apb` but are omitted from `__all__`.
- Protection/errors: `ApbProt`, `APBSlvErr`, `APBPrivilegedErr`, `APBInstructionErr`,
  `APBReadOnlyErr`, `APBWriteOnlyErr`
- Address/memory: `AddressMap`, `MemoryInterface`, `Window`, `WindowPool`, `Region`,
 `MemoryRegion`, `SparseMemoryRegion`, `PeripheralRegion`, `AddressSpace`, `Pool`

`Apb4Interface` (`apb_interface.py`) is the only feature needing an optional
dependency, `cocotbext-interface`. It is **never** a hard requirement:
`install_requires` is `cocotb` alone, and the dep is offered purely as an opt-in
extra (`pip install cocotbext-apb[interface]`).

The contract when the dep is absent:
- `import cocotbext.apb` still succeeds, and every other class works normally.
- `Apb4Interface` is still exported, but is a stub whose construction raises a
  helpful `ImportError` naming the install command.
- `HAVE_COCOTBEXT_INTERFACE` (exported) is `False`, so tests and user code can
  branch or skip. The `test_interface*` suites use it to skip, not fail.

Preserve this behaviour: never import `cocotbext.interface` at module scope
outside the guarded `try` in `apb_interface.py`.

## Key modules

| File | Responsibility |
|------|----------------|
| `apb_bus.py` | Signal containers. APB3 core + APB4 (`pstrb`, `pprot`, `pslverr`) + APB5 optional signals |
| `bus.py` | Fork of cocotb's bus helper; `from_prefix` / `from_entity`, optional-signal detection |
| `apb_base.py` | Shared config: widths, multi-device detection, logging, backpressure |
| `apb_host.py` | Host driver coroutine; `write`/`read`/`poll`/`wait`/`addaddrmap`; splits wide data across addresses |
| `apb_master.py` | Legacy `ApbMaster(ApbHost)` alias |
| `apb_device.py` | Device responder; overridable `_read`/`_write`; protection and RO/WO checks assert `pslverr` |
| `apb_slave.py` | Legacy `ApbSlave(ApbDevice)` alias |
| `apb_ram.py` | `ApbDevice` + `Memory` mixin backed by `SparseMemory` |
| `apb_monitor.py` | Passive monitor; `enable_check_sync()`/`disable_check_sync()` |
| `address_map.py` | `dict` subclass mapping register names ↔ addresses (`add`/`resolve`/`format`) |
| `address_space.py` | Hierarchical async memory model for device targets |
| `memory.py` / `sparse_memory.py` | Sync memory accessor + 4 KiB-block sparse store |
| `constants.py` / `utils.py` | Protection enum + exceptions; X/Z resolution + hexdump |

Behavioral notes:
- Optional signals are guarded everywhere with `hasattr(self.bus, "penable")` etc. Absent
  signals are simply not driven/checked — preserve this pattern when editing VIPs.
  Bus classes must honour that contract: an absent optional signal has to make
  `hasattr` return `False`. `bus.Bus` gets this for free (it never sets the attribute);
  `Apb4Interface` needs a `__getattribute__` guard because cocotbext-interface declares
  optional signals as class attributes defaulting to `None`.
- Multi-device: `psel` is a vector and `prdata` is concatenated; `device=N` selects
  `1 << N` and slices `prdata`.
- Custom devices: subclass `ApbDevice` (or legacy `ApbSlave`) and override
  `async def _read()` / `async def _write()` (see `ApbRam`).
- `ApbDevice` / `ApbRam` address lists (`privileged_addrs`, `instruction_addrs`,
  `ro_addrs`, `wo_addrs`): each entry is a single address or `[low, high)`.
  Protection mismatches raise `APBPrivilegedErr` / `APBInstructionErr`; a write
  to `ro_addrs` raises `APBReadOnlyErr` and a read from `wo_addrs` raises
  `APBWriteOnlyErr`. All are `APBSlvErr` subclasses and assert `pslverr` when
  that pin is present. Hosts should use `error_expected=True`.

## Testbench pattern

```python
from cocotbext.apb import ApbBus, ApbHost
bus = ApbBus.from_prefix(dut, "s_apb")   # maps dut.s_apb_psel, dut.s_apb_paddr, ...
host = ApbHost(bus, dut.clk)
await host.write(0x0000, 0x12345678)
await host.read(0x0000, 0x12345678)    # 2nd arg = expected value (asserts)
```

## Running tests

Two paradigms; the Make/cocotb flow is what CI runs.

**Make + cocotb (primary):**
```bash
make verilog                 # run the suite list in the root Makefile (SIM=icarus default)
make verilog SIM=verilator
make verilog SIM=xezim       # Rust SV simulator; no compile step, needs cocotb's Makefile.xezim
# single suite:
cd tests/test_basic && make clean sim WAVES=0
```
Each suite dir has a `Makefile` (`TOPLEVEL`, `MODULE=test_dut`, includes
`tests/rtlflo/cocotb_helper.mak`) and a `test_dut.py`. RTL is often generated from
`regblock.rdl` via PeakRDL (`make regblock` / `make etana`). Requires a simulator
(Icarus/Verilator/GHDL) installed.

Note: `test_misc` is NOT in the root `make verilog` list; run it manually.
The two `test_interface*` suites are in `make verilog`. They need
`cocotbext-interface` (`pip install -e .[interface]`) to actually run; without
it they skip rather than fail. `test_interface_noenable` covers the
absent-optional-signal path against a `penable`-less DUT.

**Vivado XSim (optional, `SIM=xsim` plus a pytest target):**
```bash
make venv-xsim                                # venv.2.0.0 + cocotb >= 2.0 + cocotb-vivado + -e .
source /path/to/Vivado/<version>/settings64.sh
make xsim                                     # smoke: tests/test_basic
make sim SIM=xsim                             # whole regression (auto-uses venv if present)
cd tests/test_basic && make clean sim SIM=xsim          # one suite
make vivado PYTHON=venv.2.0.0/bin/python      # all suites, one pytest test each
make vivado PYTHON=venv.2.0.0/bin/python VIVADO_ARGS="-k basic"
```
XSim has no VPI/VHPI, so cocotb's makefiles ship nothing for it; the suites'
`SIM=xsim` is intercepted in `tests/rtlflo/cocotb_helper.mak`, which includes
`tests/rtlflo/xsim_helper.mak` instead of `Makefile.sim`. That shim forwards
the already-resolved `TOPLEVEL`/`MODULE`/`VERILOG_SOURCES` to
`tests/xsim_make.py`, and `tests/vivado_env.py` holds the environment setup
(`LD_LIBRARY_PATH`, PATH) shared with the pytest path. Artifacts go to
`tests/<suite>/sim_build_xsim/` plus `results.xml` in the suite directory, so
`make clean` resets it like any other simulator; without `clean`,
cocotb-vivado's content hash skips `xvlog`/`xelab`. `tests/test_vivado.py`
drives the same `@cocotb.test()` modules through cocotb-vivado's Python runner
(`xvlog`/`xelab`, then XSI into `xsimk.so`) with per-suite build dirs under
`sim_build_vivado/`; it skips unless `COCOTB_VIVADO=1` (which the target sets),
so plain `pytest tests/` is unaffected. Keep the suite table in sync with the
root `make verilog` list. One XSim 2025.1 quirk: a combinational block
that assigns several signals through a chain of sequential `if` statements can
be left at X, so `tests/test_poll/dut.sv` uses one block per signal - check a
suspicious XSim-only failure against Icarus before changing the VIP.

**pytest + cocotb-test (secondary):**
```bash
pip install -r requirements.txt
pytest tests/                                   # config in setup.cfg [tool:pytest]
pytest tests/test_format_addr.py -v             # pure Python, no simulator
```
See `tests/README_PYTEST.md` and `tests/example_pytest_migration.md`.

## Code quality — run before finishing

```bash
make checks     # = make format + make lint + make mypy
# individually:
make format     # black cocotbext tests   (black pinned to 26.5.1)
make lint       # pyflakes cocotbext + ruff check cocotbext
make mypy       # mypy cocotbext  (config in .mypy.ini)
make pre-commit # pre-commit run --all-files
```
- flake8 config in `setup.cfg`: `max-line-length = 119`, `__init__.py:F401` ignored.
- Type hints are used in newer code (`ApbHost`, `ApbMonitor`, `AddressMap`); keep them.
- Preserve MIT headers in Daxzio files; do not alter Alex Forencich copyright in the
  memory/address-space code.

## Packaging & release

- `make dist` → `python setup.py sdist`.
- `make release GIT_TAG=x.y.z` tags git, writes `version.py`, commits, pushes tags; CI
  publishes to PyPI on tag push.
- `make git_align` syncs the vendored `tests/rtlflo` with `repos/rtlflo`.

## CI (`.github/workflows/test_checkin.yml`)

Runs on push/PR + weekly cron: `run_lint` (make lint + mypy), then a matrix of
Python 3.10–3.13 × cocotb v1.9.2 / v2.0.0, and 3.10–3.14 × cocotb master, × icarus/verilator/ghdl. Tag pushes
trigger PyPI trusted publishing. Simulator builds are cached via the `setup_*.yml`
reusable workflows.

## Gotchas

- README references `ApbLiteRam` and (historically) may mention classes not present —
  verify against `__init__.py` before relying on a symbol.
- `pyuvm/` is experimental and outside the main test flow; don't wire it into CI.
- When adding public API, export it in `cocotbext/apb/__init__.py`.
- Only create commits when explicitly asked.
