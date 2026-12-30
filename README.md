# UniCoverge RISC-V — Verified Ibex CPU Core, AHB→APB Bridge & APB GPIO (FPGA-Ready)

100% self-contained, verified, and **FPGA-synthesizable** repository containing three core Phase 4 IPs plus a live **Arty A7-35T (`xc7a35tcsg324-1`)** demo integrating all three together.

> **Zero external dependencies:** All 59 Ibex RTL/primitive `.sv` files and 14 include headers are bundled directly inside `01_ibex_cpu_core/`. Every Vivado TCL script uses relative paths.

---

## Repository Structure

| Folder | IP / Purpose | Top Module | Verification TB |
|---|---|---|---|
| `01_ibex_cpu_core/` | lowRISC Ibex **RV32IMC** CPU Core (self-contained) | `ibex_top` | `tb_ibex_full_verif.sv` |
| `02_ahb_to_apb_bridge/` | AMBA **AHB-to-APB Bridge** (timing-fixed) + APB Decoder | `ahb_to_apb_bridge` | `tb_ahb_to_apb_full_verif.sv` |
| `03_apb_gpio/` | 32-bit **APB GPIO** (edge/level IRQ, W1C, 2-FF sync) | `apb_gpio` | `tb_apb_gpio_full_verif.sv` |
| `04_integrated_fpga_demo/` | **CPU + AHB + Bridge + GPIO** + `boot_firmware.mem` + `.xdc` | `fpga_top` | `tb_fpga_demo.sv` |
| `reports/` | Re-verified simulation logs & synthesis check output | — | — |

---

## Re-Verified Results (Vivado 2025.2 `xsim` + `xcrg --cc_type sbct`)

| IP | Directed Tests | SVA Failures | Statement | Branch | Condition | Toggle | Covergroups / FSM |
|---|---|---|---|---|---|---|---|
| **01. Ibex RV32IMC Core** | **48 / 48 PASS** | **0** | **79.60%** *(100% on 7 mods)* | **52.07%** | **60.12%** | **44.02%** | 85% FSM / 100% Bus & IRQ |
| **02. AHB → APB Bridge** | **35 / 35 PASS** | **0** | **94.74%** *(100% decoder/RAM)* | **93.75%** | **100.00%** | **97.05%** | **100.00%** *(incl. FSM)* |
| **03. APB GPIO** | **38 / 38 PASS** | **0** | **100.00%** | **100.00%** | **100.00%** | **40.00%** | **100.00%** *(all 2 CGs)* |
| **04. FPGA Demo (`fpga_top`)** | **6 / 6 PASS** | — | Full RTL + `boot_firmware.mem` verified | — | — | — | Synthesis-checked |

---

## Memory Map (`04_integrated_fpga_demo`)

| Address Range | Target | Notes |
|---|---|---|
| `0x0000_0000 – 0x0000_0FFF` | SRAM 0 (4 KB Boot/Code) | Pre-loaded with `boot_firmware.mem` (boot @ `0x0000_0080`) |
| `0x2000_0000 – 0x2000_03FF` | SRAM 1 (1 KB Data) | Scratch data RAM |
| `0x4000_0000 – 0x4000_0FFF` | APB Slot 0 — Scratch RAM | Zero/1-wait test slave |
| `0x4000_1000 – 0x4000_1FFF` | **APB Slot 1 — GPIO** | `0x00` DIR, `0x04` DATAOUT, `0x08` DATAIN, `0x0C` INTEN, `0x10` INTSTAT (W1C), `0x14` INTTYPE |
| Unmapped | Default Error Slave | 2-cycle AHB `ERROR` / APB `PSLVERR` |

---

## How to Run on Real FPGA (Vivado 2025.2)

1. **Create the project:**
   ```tcl
   source 04_integrated_fpga_demo/vivado/build_fpga_project.tcl
   ```
2. **Open** `04_integrated_fpga_demo/vivado/fpga_demo_proj/fpga_demo_proj.xpr` in Vivado.
3. *(Optional)* **Run Behavioral Simulation** (`tb_fpga_demo`) to verify `led_o == (sw_i ^ btn_i)`.
4. **Generate Bitstream** and program the **Digilent Arty A7-35T (`xc7a35tcsg324-1`)**.
   - *(For **Basys 3 `xc7a35tcpg236-1`**: switch part in Project Settings, uncomment the Basys 3 pins in `constraints/arty_a7_35t.xdc`, and invert `rst_n_i` because Basys 3's center button `U18` is active-high.)*
5. **Hardware Check on Board:**
   - The embedded `boot_firmware.mem` runs on the Ibex CPU, polls `sw_i[3:0]` and `btn_i[3:0]` via **AHB → APB Bridge → GPIO**, computes `sw_i ^ btn_i` in the ALU, and drives `led_o[3:0]` live!
   - Flip any slide switch or press any pushbutton → the corresponding LED toggles immediately!

### Standalone IP Projects
- **CPU Core:** `source 01_ibex_cpu_core/vivado/create_ibex_proj.tcl`
- **AHB→APB Bridge:** `source 02_ahb_to_apb_bridge/vivado/create_bridge_proj.tcl`
- **APB GPIO:** `source 03_apb_gpio/vivado/create_gpio_proj.tcl`

---

## Key Integration Fixes Included
- **`ahb_to_apb_bridge.v`:** Fixed `ST_IDLE`/`ST_ACCESS` → `ST_SETUP` address/write latch lag and aligned `HWDATA` capture from AHB data phase into APB setup/access phases (0 SVA failures, 100% FSM coverage).
- **`ahb_interconnect.v`:** Registered `trans_active_q` so the default slave's 2-cycle `ERROR` response fires reliably even when `HTRANS` returns to `IDLE`.
- **`ahb_sram_slave.v`:** Parameterized depth (`$clog2(MEM_DEPTH)`), added byte/halfword/word write enables (`HSIZE` + `addr[1:0]`), and added `INIT_FILE` support for FPGA Block RAM initialization.
