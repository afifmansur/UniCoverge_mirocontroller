# UniCoverge RISC-V — Verified CPU Core, AHB→APB Bridge & APB GPIO

Self-contained, verified, and FPGA-synthesizable repository containing three Phase 4 IPs for the UniCoverge RV32 microcontroller.

> **Zero external dependencies:** All 59 Ibex RTL/primitive `.sv` files and 14 include headers are bundled directly inside `01_ibex_cpu_core/`. Every Vivado TCL script uses relative paths.

---

## Repository Structure

| Folder | IP | Top Module | Verification TB |
|---|---|---|---|
| `01_ibex_cpu_core/` | lowRISC Ibex **RV32IMC** CPU Core (self-contained) | `ibex_top` | `tb_ibex_full_verif.sv` |
| `02_ahb_to_apb_bridge/` | AMBA **AHB-to-APB Bridge** (timing-fixed) + APB Decoder | `ahb_to_apb_bridge` | `tb_ahb_to_apb_full_verif.sv` |
| `03_apb_gpio/` | 32-bit **APB GPIO** (edge/level IRQ, W1C, 2-FF sync) | `apb_gpio` | `tb_apb_gpio_full_verif.sv` |

---

## Verification Results (Vivado 2025.2 `xsim` + `xcrg --cc_type sbct`)

| IP | Tests | SVA Failures | Statement | Branch | Condition | Toggle | Covergroups / FSM |
|---|---|---|---|---|---|---|---|
| **01. Ibex RV32IMC Core** | **48 / 48 PASS** | **0** | **79.60%** *(100% on 7 mods)* | **52.07%** | **60.12%** | **44.02%** | 85% FSM / 100% Bus & IRQ |
| **02. AHB → APB Bridge** | **35 / 35 PASS** | **0** | **94.74%** *(100% decoder/RAM)* | **93.75%** | **100.00%** | **97.05%** | **100.00%** *(incl. FSM)* |
| **03. APB GPIO** | **38 / 38 PASS** | **0** | **100.00%** | **100.00%** | **100.00%** | **40.00%** | **100.00%** *(all 2 CGs)* |

---

## How to Open in Vivado 2025.2

Target part in all scripts: **`xc7a35tcsg324-1`** (Digilent Arty A7-35T; switchable to Basys 3 `xc7a35tcpg236-1` in Project Settings).

```tcl
# 01. Ibex RV32IMC Core
source 01_ibex_cpu_core/vivado/create_ibex_proj.tcl

# 02. AHB-to-APB Bridge
source 02_ahb_to_apb_bridge/vivado/create_bridge_proj.tcl

# 03. APB GPIO
source 03_apb_gpio/vivado/create_gpio_proj.tcl
```

---

## Key Bridge Timing Fix Included
- **`02_ahb_to_apb_bridge/rtl/ahb_to_apb_bridge.v`:** Fixed `ST_IDLE`/`ST_ACCESS` → `ST_SETUP` address/write latch lag and aligned `HWDATA` capture from AHB data phase into APB setup/access phases (`0` SVA failures, `100%` FSM coverage).
