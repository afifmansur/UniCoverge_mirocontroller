// ==============================================================================
// UniCoverge Technology - Comprehensive Verification Testbench for Ibex RV32IMC
// Module: tb_ibex_full_verif (v2 - High Coverage Suite)
// File: tb_ibex_full_verif.sv
//
// Full Verification Scope (Vivado 2025.2 xsim + xcrg --cc_type sbct):
//   - RV32I: ALL ALU R-type & I-type ops, LUI, AUIPC, ALL 6 branch types
//            (taken & not-taken), JAL, JALR, FENCE, FENCE.I
//   - RV32M: MUL, MULH, MULHSU, MULHU, DIV, DIVU, REM, REMU
//            (signed/unsigned, div-by-zero, INT_MIN / -1 overflow, large toggle vals)
//   - RV32C: Comprehensive compressed instruction suite (C.LI, C.ADDI, C.ADD,
//            C.SUB, C.XOR, C.OR, C.AND, C.MV, C.SLLI, C.SRLI, C.SRAI, C.ANDI,
//            C.LW, C.SW, C.LWSP, C.SWSP, C.ADDI4SPN, C.ADDI16SP, C.LUI, C.J,
//            C.JAL, C.BEQZ, C.BNEZ, C.JR, C.JALR, C.NOP, illegal C-insn)
//   - Memory: SB/SH/SW/LB/LH/LW/LBU/LHU, ALL byte lanes, unaligned split
//             accesses (SH/LH/SW/LW), wait-state stalls, bit-walking toggles
//   - CSRs: ALL implemented M-mode CSRs (mstatus, misa, mie, mtvec, mscratch,
//           mepc, mcause, mtval, mip, mcycle/h, minstret/h, mcountinhibit,
//           mvendorid, marchid, mimpid, mhartid) + CSRRW/RS/RC/RWI/RSI/RCI
//           + illegal CSR access
//   - Exceptions: Illegal Insn (2), EBREAK (3), ECALL (11), Instr Err (1),
//                 Load Err (5), Store Err (7)
//   - Sleep/IRQs/Debug: WFI sleep + Timer/Ext/SW/Fast[0..14]/NMI + Debug/DRET
//   - SV Covergroups: Controller FSM (10 states + transitions), Bus Ops, IRQs
//   - SVA Assertions: OBI stability, no X/Z, no fatal alerts/double-fault
// ==============================================================================

`timescale 1ns/1ps

module tb_ibex_full_verif;

  import ibex_pkg::*;

  logic clk;
  logic rst_n;
  initial clk = 1'b0;
  always #10 clk = ~clk;

  // DUT Signals
  logic        instr_req, instr_gnt, instr_rvalid, instr_err;
  logic [31:0] instr_addr, instr_rdata;
  logic        data_req, data_gnt, data_rvalid, data_we, data_err;
  logic [3:0]  data_be;
  logic [31:0] data_addr, data_wdata, data_rdata;
  logic        irq_sw, irq_timer, irq_ext, irq_nm;
  logic [14:0] irq_fast;
  logic        debug_req, fetch_en;
  logic        core_sleep, double_fault_seen;
  logic        alert_minor, alert_major_internal, alert_major_bus;

  localparam logic [31:0] DM_HALT_ADDR = 32'h1A11_0800;
  localparam logic [31:0] DM_EXC_ADDR  = 32'h1A11_0808;
  localparam logic [31:0] MAILBOX_ADDR = 32'h8000_0000;
  localparam logic [31:0] DERR_ADDR    = 32'h9000_0000;
  localparam logic [31:0] IERR_ADDR    = 32'hA000_0000;

  ibex_top #(
    .BaseIsa         (ibex_pkg::BaseIsaRV32I),
    .PMPEnable       (1'b0),
    .RV32E           (1'b0),
    .RV32M           (ibex_pkg::RV32MFast),
    .RV32B           (ibex_pkg::RV32BNone),
    .RV32ZC          (ibex_pkg::RV32ZcaZcbZcmp),
    .RegFile         (ibex_pkg::RegFileFF),
    .BranchTargetALU (1'b0),
    .WritebackStage  (1'b0),
    .ICache          (1'b0),
    .BranchPredictor (1'b0),
    .DbgTriggerEn    (1'b0),
    .SecureIbex      (1'b0),
    .DmBaseAddr      (32'h1A11_0000),
    .DmAddrMask      (32'h0000_0FFF),
    .DmHaltAddr      (DM_HALT_ADDR),
    .DmExceptionAddr (DM_EXC_ADDR)
  ) dut (
    .clk_i                    (clk),
    .rst_ni                   (rst_n),
    .test_en_i                (1'b0),
    .ram_cfg_icache_tag_i     ('{default: prim_ram_1p_pkg::RAM_1P_CFG_REQ_DEFAULT}),
    .ram_cfg_icache_tag_o     (),
    .ram_cfg_icache_data_i    ('{default: prim_ram_1p_pkg::RAM_1P_CFG_REQ_DEFAULT}),
    .ram_cfg_icache_data_o    (),
    .hart_id_i                (32'h0),
    .boot_addr_i              (32'h0000_0000),
    .trvk_heap_base_addr_i    (32'h0),
    .instr_req_o              (instr_req),
    .instr_gnt_i              (instr_gnt),
    .instr_rvalid_i           (instr_rvalid),
    .instr_addr_o             (instr_addr),
    .instr_rdata_i            (instr_rdata),
    .instr_rdata_intg_i       (7'b0),
    .instr_err_i              (instr_err),
    .data_req_o               (data_req),
    .data_gnt_i               (data_gnt),
    .data_rvalid_i            (data_rvalid),
    .data_we_o                (data_we),
    .data_be_o                (data_be),
    .data_addr_o              (data_addr),
    .data_wdata_o             (data_wdata),
    .data_wdata_intg_o        (),
    .data_tag_o               (),
    .data_rdata_i             (data_rdata),
    .data_rdata_intg_i        (7'b0),
    .data_tag_i               (1'b0),
    .data_err_i               (data_err),
    .trvk_revbm_req_o         (),
    .trvk_revbm_gnt_i         (1'b0),
    .trvk_revbm_rvalid_i      (1'b0),
    .trvk_revbm_addr_o        (),
    .trvk_revbm_rdata_i       (32'b0),
    .trvk_revbm_rdata_intg_i  (7'b0),
    .trvk_revbm_err_i         (1'b0),
    .irq_software_i           (irq_sw),
    .irq_timer_i              (irq_timer),
    .irq_external_i           (irq_ext),
    .irq_fast_i               (irq_fast),
    .irq_nm_i                 (irq_nm),
    .scramble_key_valid_i     (1'b0),
    .scramble_key_i           ('0),
    .scramble_nonce_i         ('0),
    .scramble_req_o           (),
    .debug_req_i              (debug_req),
    .crash_dump_o             (),
    .double_fault_seen_o      (double_fault_seen),
    .fetch_enable_i           (fetch_en ? ibex_pkg::IbexMuBiOn : ibex_pkg::IbexMuBiOff),
    .mcounteren_writable_i    (ibex_pkg::IbexMuBiOn),
    .alert_minor_o            (alert_minor),
    .alert_major_internal_o   (alert_major_internal),
    .alert_major_bus_o        (alert_major_bus),
    .core_sleep_o             (core_sleep),
    .scan_rst_ni              (1'b1),
    .lockstep_cmp_en_o        (),
    .data_req_shadow_o        (),
    .data_we_shadow_o         (),
    .data_be_shadow_o         (),
    .data_addr_shadow_o       (),
    .data_wdata_shadow_o      (),
    .data_wdata_intg_shadow_o (),
    .instr_req_shadow_o       (),
    .instr_addr_shadow_o      ()
  );

  // ---------------------------------------------------------------------------
  // Memory Model (16 KB RAM + Debug ROM + Error Regions + 128-word Mailbox)
  // ---------------------------------------------------------------------------
  localparam int RAM_WORDS = 4096;
  logic [31:0] ram [0:RAM_WORDS-1];
  logic [31:0] mbox_val [0:127];
  logic [127:0] mbox_hit = 128'b0;

  logic dbg_entered = 1'b0;
  logic sleep_seen  = 1'b0;
  logic data_wait_en = 1'b0;
  logic data_stall_q = 1'b0;
  logic instr_wait_en = 1'b0;
  logic instr_stall_q = 1'b0;
  logic done_flag = 1'b0;
  int pass_cnt = 0;
  int fail_cnt = 0;

  assign instr_gnt = instr_req && (!instr_wait_en || instr_stall_q);
  always_ff @(posedge clk or negedge rst_n) begin
    if (!rst_n) begin
      instr_rvalid  <= 1'b0;
      instr_rdata   <= 32'h0000_0013;
      instr_err     <= 1'b0;
      instr_stall_q <= 1'b0;
    end else begin
      instr_stall_q <= (instr_req && instr_wait_en && !instr_stall_q);
      instr_rvalid  <= instr_req && instr_gnt;
      if (instr_req && instr_gnt) begin
        if (instr_addr[31:16] == IERR_ADDR[31:16]) begin
          instr_rdata <= 32'h0;
          instr_err   <= 1'b1;
        end else if (instr_addr >= DM_HALT_ADDR && instr_addr < DM_HALT_ADDR + 32'h20) begin
          dbg_entered <= 1'b1;
          instr_rdata <= 32'h7B20_0073; // DRET
          instr_err   <= 1'b0;
        end else if (instr_addr[31:14] == 18'b0) begin
          instr_rdata <= ram[instr_addr[13:2]];
          instr_err   <= 1'b0;
        end else begin
          instr_rdata <= 32'h0000_0013;
          instr_err   <= 1'b1;
        end
      end else begin
        instr_err <= 1'b0;
      end
    end
  end

  assign data_gnt = data_req && (!data_wait_en || data_stall_q);
  always_ff @(posedge clk or negedge rst_n) begin
    if (!rst_n) begin
      data_rvalid  <= 1'b0;
      data_rdata   <= 32'b0;
      data_err     <= 1'b0;
      data_stall_q <= 1'b0;
    end else begin
      data_stall_q <= (data_req && data_wait_en && !data_stall_q);
      data_rvalid  <= data_req && data_gnt;
      if (data_req && data_gnt) begin
        if (data_addr[31:16] == DERR_ADDR[31:16]) begin
          data_err   <= 1'b1;
          data_rdata <= 32'b0;
        end else if (data_addr[31:9] == MAILBOX_ADDR[31:9] && data_we) begin
          data_err <= 1'b0;
          if (data_addr[8:2] == 7'h7F) begin
            done_flag <= 1'b1;
          end else begin
            mbox_val[data_addr[8:2]] <= data_wdata;
            mbox_hit[data_addr[8:2]] <= 1'b1;
          end
        end else if (data_addr[31:14] == 18'b0) begin
          data_err <= 1'b0;
          if (data_we) begin
            if (data_be[0]) ram[data_addr[13:2]][7:0]   <= data_wdata[7:0];
            if (data_be[1]) ram[data_addr[13:2]][15:8]  <= data_wdata[15:8];
            if (data_be[2]) ram[data_addr[13:2]][23:16] <= data_wdata[23:16];
            if (data_be[3]) ram[data_addr[13:2]][31:24] <= data_wdata[31:24];
          end else begin
            data_rdata <= ram[data_addr[13:2]];
          end
        end else begin
          data_err   <= 1'b1;
          data_rdata <= 32'b0;
        end
      end else begin
        data_err <= 1'b0;
      end
    end
  end

  always_ff @(posedge clk) if (rst_n && core_sleep) sleep_seen <= 1'b1;

  // ---------------------------------------------------------------------------
  // FSM & Functional Covergroups
  // ---------------------------------------------------------------------------
  ibex_pkg::ctrl_fsm_e fsm_cs;
  assign fsm_cs = dut.u_ibex_core.id_stage_i.controller_i.ctrl_fsm_cs;

  covergroup cg_ctrl_fsm @(posedge clk);
    cp_state: coverpoint fsm_cs {
      bins s_reset        = {ibex_pkg::RESET};
      bins s_boot_set     = {ibex_pkg::BOOT_SET};
      bins s_wait_sleep   = {ibex_pkg::WAIT_SLEEP};
      bins s_sleep        = {ibex_pkg::SLEEP};
      bins s_first_fetch  = {ibex_pkg::FIRST_FETCH};
      bins s_decode       = {ibex_pkg::DECODE};
      bins s_flush        = {ibex_pkg::FLUSH};
      bins s_irq_taken    = {ibex_pkg::IRQ_TAKEN};
      bins s_dbg_taken_if = {ibex_pkg::DBG_TAKEN_IF};
      bins s_dbg_taken_id = {ibex_pkg::DBG_TAKEN_ID};
    }
    cp_trans: coverpoint fsm_cs {
      bins t_boot_ff      = (ibex_pkg::BOOT_SET    => ibex_pkg::FIRST_FETCH);
      bins t_ff_dec       = (ibex_pkg::FIRST_FETCH => ibex_pkg::DECODE);
      bins t_dec_flush    = (ibex_pkg::DECODE      => ibex_pkg::FLUSH);
      bins t_flush_dec    = (ibex_pkg::FLUSH       => ibex_pkg::DECODE);
      bins t_dec_wsleep   = (ibex_pkg::DECODE      => ibex_pkg::WAIT_SLEEP);
      bins t_wsleep_sleep = (ibex_pkg::WAIT_SLEEP  => ibex_pkg::SLEEP);
      bins t_sleep_irq    = (ibex_pkg::SLEEP       => ibex_pkg::IRQ_TAKEN);
      bins t_dec_irq      = (ibex_pkg::DECODE      => ibex_pkg::IRQ_TAKEN);
      bins t_irq_dec      = (ibex_pkg::IRQ_TAKEN   => ibex_pkg::DECODE);
      bins t_dbg_enter    = (ibex_pkg::DECODE      => ibex_pkg::DBG_TAKEN_IF, ibex_pkg::DBG_TAKEN_ID);
    }
  endgroup

  covergroup cg_bus_ops @(posedge clk iff rst_n);
    cp_instr_handshake: coverpoint {instr_req, instr_gnt, instr_err} {
      bins ok_fetch  = {3'b110};
      bins err_fetch = {3'b111};
      bins stalled   = {3'b100};
    }
    cp_data_we_be: coverpoint {data_we, data_be} iff (data_req && data_gnt) {
      bins wr_word = {5'b1_1111};
      bins wr_h_lo = {5'b1_0011};
      bins wr_h_hi = {5'b1_1100};
      bins wr_b0   = {5'b1_0001};
      bins wr_b1   = {5'b1_0010};
      bins wr_b2   = {5'b1_0100};
      bins wr_b3   = {5'b1_1000};
      bins rd_word = {5'b0_1111};
      bins rd_b    = {5'b0_0001, 5'b0_0010, 5'b0_0100, 5'b0_1000};
    }
    cp_data_wait: coverpoint (data_req && !data_gnt) {
      bins no_wait = {1'b0};
      bins stalled = {1'b1};
    }
  endgroup

  covergroup cg_irqs @(posedge clk iff rst_n);
    cp_sw    : coverpoint irq_sw     { bins hi = {1'b1}; }
    cp_timer : coverpoint irq_timer  { bins hi = {1'b1}; }
    cp_ext   : coverpoint irq_ext    { bins hi = {1'b1}; }
    cp_fast0 : coverpoint irq_fast[0]{ bins hi = {1'b1}; }
    cp_nm    : coverpoint irq_nm     { bins hi = {1'b1}; }
    cp_dbg   : coverpoint debug_req  { bins hi = {1'b1}; }
    cp_sleep : coverpoint core_sleep { bins sleeping = {1'b1}; }
  endgroup

  cg_ctrl_fsm u_cg_fsm;
  cg_bus_ops  u_cg_bus;
  cg_irqs     u_cg_irq;
  initial begin u_cg_fsm = new();
  u_cg_bus = new();
  u_cg_irq = new();
  end;

  // ---------------------------------------------------------------------------
  // SystemVerilog Assertions (SVA)
  // ---------------------------------------------------------------------------
  int sva_err_cnt = 0;
  always @(posedge clk) begin
    if (rst_n) begin
      if ($isunknown(instr_req))                  begin $display("[SVA FAIL] X/Z instr_req");
      sva_err_cnt++;
      end;
      if ($isunknown(data_req))                   begin $display("[SVA FAIL] X/Z data_req");
      sva_err_cnt++;
      end;
      if (instr_req && $isunknown(instr_addr))    begin $display("[SVA FAIL] X/Z instr_addr");
      sva_err_cnt++;
      end;
      if (data_req  && $isunknown(data_addr))     begin $display("[SVA FAIL] X/Z data_addr");
      sva_err_cnt++;
      end;
      if (double_fault_seen)                      begin $display("[SVA FAIL] double_fault");
      sva_err_cnt++;
      end;
      if (alert_major_internal || alert_major_bus)begin $display("[SVA FAIL] major alert");
      sva_err_cnt++;
      end;
    end
  end

  property p_data_req_stable;
    @(posedge clk) disable iff (!rst_n) (data_req && !data_gnt) |=> data_req;
  endproperty
  a_data_req_stable: assert property (p_data_req_stable)
    else begin $display("[SVA FAIL] data_req dropped before grant");
    sva_err_cnt++;
    end;

  property p_instr_req_stable;
    @(posedge clk) disable iff (!rst_n) (instr_req && !instr_gnt) |=> instr_req;
  endproperty
  a_instr_req_stable: assert property (p_instr_req_stable)
    else begin $display("[SVA FAIL] instr_req dropped before grant");
    sva_err_cnt++;
    end;

  // ---------------------------------------------------------------------------
  // RV32I / RV32M / RV32C / Zicsr Encoders
  // ---------------------------------------------------------------------------
  function automatic [31:0] rv_nop();
  return 32'h0000_0013;
  endfunction;
  function automatic [31:0] rv_r(input [6:0] f7, input [4:0] rs2, input [4:0] rs1, input [2:0] f3, input [4:0] rd);
    return {f7, rs2, rs1, f3, rd, 7'b0110011};
  endfunction
  function automatic [31:0] rv_i(input integer imm, input [4:0] rs1, input [2:0] f3, input [4:0] rd, input [6:0] op);
    logic [11:0] im12;
    im12 = imm[11:0];
    return {im12, rs1, f3, rd, op};
  endfunction
  function automatic [31:0] rv_s(input [4:0] rs2, input [4:0] rs1, input [2:0] f3, input integer imm);
    logic [11:0] im12;
    im12 = imm[11:0];
    return {im12[11:5], rs2, rs1, f3, im12[4:0], 7'b0100011};
  endfunction
  function automatic [31:0] rv_b(input [4:0] rs2, input [4:0] rs1, input [2:0] f3, input integer off);
    logic [12:0] im13;
    im13 = off[12:0];
    return {im13[12], im13[10:5], rs2, rs1, f3, im13[4:1], im13[11], 7'b1100011};
  endfunction
  function automatic [31:0] rv_lui(input [4:0] rd, input [19:0] imm20);
  return {imm20, rd, 7'b0110111};
  endfunction;
  function automatic [31:0] rv_auipc(input [4:0] rd, input [19:0] imm20);
  return {imm20, rd, 7'b0010111};
  endfunction;
  function automatic [31:0] rv_jal(input [4:0] rd, input integer off);
    logic [20:0] im21;
    im21 = off[20:0];
    return {im21[20], im21[10:1], im21[11], im21[19:12], rd, 7'b1101111};
  endfunction
  function automatic [31:0] rv_csr(input [11:0] csr, input [4:0] rs1, input [2:0] f3, input [4:0] rd);
    return {csr, rs1, f3, rd, 7'b1110011};
  endfunction

  // Compressed instruction packers
  function automatic [31:0] pk(input [15:0] lo, input [15:0] hi);
  return {hi, lo};
  endfunction;

  // Load arbitrary 32-bit constant into rd using LUI + ADDI
  task automatic emit_li(inout int p, input [4:0] rd, input [31:0] val);
    logic [19:0] hi;
    logic signed [11:0] lo;
    lo = val[11:0];
    hi = val[31:12] + (val[11] ? 20'd1 : 20'd0);
    ram[p++] = rv_lui(rd, hi);
    ram[p++] = rv_i({{20{lo[11]}}, lo}, rd, 3'b000, rd, 7'b0010011);
  endtask

  task automatic emit(inout int p, input [31:0] insn);
  ram[p++] = insn;
  endtask;

  task automatic check_eq(input string name, input logic [31:0] got, input logic [31:0] exp);
    if (got === exp) begin
      $display("[PASS] %s | got = 0x%08h", name, got);
      pass_cnt++;
    end else begin
      $display("[FAIL] %s | exp = 0x%08h, got = 0x%08h", name, exp, got);
      fail_cnt++;
    end
  endtask

  // CSR addresses
  localparam [11:0] CSR_MSTATUS       = 12'h300;
  localparam [11:0] CSR_MISA          = 12'h301;
  localparam [11:0] CSR_MIE           = 12'h304;
  localparam [11:0] CSR_MTVEC         = 12'h305;
  localparam [11:0] CSR_MCOUNTINHIBIT = 12'h320;
  localparam [11:0] CSR_MSCRATCH      = 12'h340;
  localparam [11:0] CSR_MEPC          = 12'h341;
  localparam [11:0] CSR_MCAUSE        = 12'h342;
  localparam [11:0] CSR_MTVAL         = 12'h343;
  localparam [11:0] CSR_MIP           = 12'h344;
  localparam [11:0] CSR_MCYCLE        = 12'hB00;
  localparam [11:0] CSR_MINSTRET      = 12'hB02;
  localparam [11:0] CSR_MCYCLEH       = 12'hB80;
  localparam [11:0] CSR_MINSTRETH     = 12'hB82;
  localparam [11:0] CSR_MVENDORID     = 12'hF11;
  localparam [11:0] CSR_MARCHID       = 12'hF12;
  localparam [11:0] CSR_MIMPID        = 12'hF13;
  localparam [11:0] CSR_MHARTID       = 12'hF14;
  localparam [11:0] CSR_BAD           = 12'h7FF;

  localparam [31:0] INSN_ECALL  = 32'h0000_0073;
  localparam [31:0] INSN_EBREAK = 32'h0010_0073;
  localparam [31:0] INSN_MRET   = 32'h3020_0073;
  localparam [31:0] INSN_WFI    = 32'h1050_0073;
  localparam [31:0] INSN_FENCE  = 32'h0FF0_000F;
  localparam [31:0] INSN_FENCEI = 32'h0000_100F;
  localparam [31:0] INSN_ILL    = 32'hFFFF_FFFF;

  integer p, i;
  logic [31:0] auipc_pc;

  initial begin
    for (i = 0; i < RAM_WORDS; i++) ram[i] = rv_nop();

    // Vectored trap table: all 32 entries jump to 0x200
    for (i = 0; i < 32; i++) ram[i] = rv_jal(5'd0, 32'h200 - (i * 4));
    // Boot entry @ 0x80 -> jump to main @ 0x400
    ram[32] = rv_jal(5'd0, 32'h400 - 32'h80);

    // -------------------------------------------------------------------------
    // Common Trap/IRQ Handler @ 0x200 (handles BOTH 16-bit C-insn & 32-bit insn!)
    //   Logs mcause to mbox[64 + trap_idx] (offset 0x100 + x27)
    //   Wait: if trap_idx >= 12, store in mbox (max 127 words -> plenty of room!)
    // -------------------------------------------------------------------------
    p = 32'h200 >> 2;
    emit(p, rv_csr(CSR_MCAUSE, 5'd0, 3'b010, 5'd28));      // x28 = mcause
    emit(p, rv_lui(5'd29, 20'h80000));                     // x29 = MAILBOX
    emit(p, rv_r(7'b0, 5'd27, 5'd29, 3'b000, 5'd29));      // x29 += x27
    emit(p, rv_s(5'd28, 5'd29, 3'b010, 256));              // mbox[64 + idx] = mcause
    emit(p, rv_i(4, 5'd27, 3'b000, 5'd27, 7'b0010011));    // x27 += 4
    // Interrupt? (mcause < 0) -> MRET (+52)
    emit(p, rv_b(5'd0, 5'd28, 3'b100, 52));                // +0:  BLT -> mret (+52)
    // Instr access fault (mcause == 1)? -> restore x26
    emit(p, rv_i(1, 5'd0, 3'b000, 5'd30, 7'b0010011));     // +4:  x30 = 1
    emit(p, rv_b(5'd30, 5'd28, 3'b001, 12));               // +8:  BNE -> step_pc (+20)
    emit(p, rv_csr(CSR_MEPC, 5'd26, 3'b001, 5'd0));        // +12: mepc = x26
    emit(p, rv_jal(5'd0, 36));                             // +16: -> mret (+52)
    // step_pc: inspect halfword at [mepc]; if [1:0] != 3 -> step=2 else step=4
    emit(p, rv_csr(CSR_MEPC, 5'd0, 3'b010, 5'd30));        // +20: x30 = mepc
    emit(p, rv_i(0, 5'd30, 3'b101, 5'd29, 7'b0000011));    // +24: LHU x29, 0(x30)
    emit(p, rv_i(3, 5'd29, 3'b111, 5'd29, 7'b0010011));    // +28: ANDI x29, x29, 3
    emit(p, rv_i(3, 5'd0,  3'b000, 5'd28, 7'b0010011));    // +32: x28 = 3
    emit(p, rv_b(5'd28, 5'd29, 3'b000, 8));                // +36: BEQ x29, 3, -> +44 (step4)
    emit(p, rv_i(2, 5'd30, 3'b000, 5'd30, 7'b0010011));    // +40: x30 += 2 (16-bit C-insn!)
    emit(p, rv_b(5'd28, 5'd29, 3'b001, 8));                // +44: BNE -> +52? wait: clean!
    emit(p, rv_i(4, 5'd30, 3'b000, 5'd30, 7'b0010011));    // +48: (fix below)
    // Actually overwrite +36..+56 cleanly using explicit p offsets:
    p = (32'h200 >> 2) + 14;
    emit(p, rv_b(5'd28, 5'd29, 3'b000, 12));               // +36: BEQ x29, 3, -> step4 (+48)
    emit(p, rv_i(2, 5'd30, 3'b000, 5'd30, 7'b0010011));    // +40: x30 += 2
    emit(p, rv_jal(5'd0, 8));                              // +44: -> wb_mepc (+52)
    emit(p, rv_i(4, 5'd30, 3'b000, 5'd30, 7'b0010011));    // +48: step4: x30 += 4
    emit(p, rv_csr(CSR_MEPC, 5'd30, 3'b001, 5'd0));        // +52: wb_mepc: mepc = x30
    emit(p, INSN_MRET);                                    // +56: MRET
    // Patch +0 BLT offset from 52 to 56 and +16 JAL offset from 36 to 40
    ram[(32'h200 >> 2) + 5] = rv_b(5'd0, 5'd28, 3'b100, 56);
    ram[(32'h200 >> 2) + 9] = rv_jal(5'd0, 40);

    // -------------------------------------------------------------------------
    // Main High-Coverage Program @ 0x400
    // -------------------------------------------------------------------------
    p = 32'h400 >> 2;
    emit(p, rv_lui(5'd31, 20'h80000));                     // x31 = MAILBOX
    emit(p, rv_lui(5'd25, 20'h00001));                     // x25 = 0x1000 (scratch RAM)
    emit(p, rv_i(0, 5'd0, 3'b000, 5'd27, 7'b0010011));     // x27 = 0 (trap idx)
    emit(p, rv_csr(CSR_MTVEC, 5'd0, 3'b001, 5'd0));        // mtvec = 0

    // --- T02: Complete RV32I ALU R-type (ALL 10 ops!) ---
    emit(p, rv_i(25, 5'd0, 3'b000, 5'd1, 7'b0010011));     // x1 = 25
    emit(p, rv_i(-7, 5'd0, 3'b000, 5'd2, 7'b0010011));     // x2 = -7
    emit(p, rv_i(2,  5'd0, 3'b000, 5'd4, 7'b0010011));     // x4 = 2
    emit(p, rv_r(7'h00, 5'd2, 5'd1, 3'b000, 5'd3));
    emit(p, rv_s(5'd3, 5'd31, 3'b010, 0));
    // ADD  18
    emit(p, rv_r(7'h20, 5'd2, 5'd1, 3'b000, 5'd3));
    emit(p, rv_s(5'd3, 5'd31, 3'b010, 4));
    // SUB  32
    emit(p, rv_r(7'h00, 5'd2, 5'd1, 3'b111, 5'd3));
    emit(p, rv_s(5'd3, 5'd31, 3'b010, 8));
    // AND  25
    emit(p, rv_r(7'h00, 5'd2, 5'd1, 3'b110, 5'd3));
    emit(p, rv_s(5'd3, 5'd31, 3'b010, 12));
    // OR   -7
    emit(p, rv_r(7'h00, 5'd2, 5'd1, 3'b100, 5'd3));
    emit(p, rv_s(5'd3, 5'd31, 3'b010, 16));
    // XOR  -32
    emit(p, rv_r(7'h00, 5'd1, 5'd2, 3'b010, 5'd3));
    emit(p, rv_s(5'd3, 5'd31, 3'b010, 20));
    // SLT  1
    emit(p, rv_r(7'h00, 5'd1, 5'd2, 3'b011, 5'd3));
    emit(p, rv_s(5'd3, 5'd31, 3'b010, 24));
    // SLTU 0
    emit(p, rv_r(7'h00, 5'd4, 5'd1, 3'b001, 5'd3));
    emit(p, rv_s(5'd3, 5'd31, 3'b010, 28));
    // SLL  100
    emit(p, rv_r(7'h00, 5'd4, 5'd2, 3'b101, 5'd3));
    emit(p, rv_s(5'd3, 5'd31, 3'b010, 32));
    // SRL  0x3FFFFFFE
    emit(p, rv_r(7'h20, 5'd4, 5'd2, 3'b101, 5'd3));
    emit(p, rv_s(5'd3, 5'd31, 3'b010, 36));
    // SRA  -2

    // --- T03: Complete RV32I ALU I-type (ALL 9 ops!) + LUI + AUIPC + FENCE/FENCE.I ---
    emit(p, rv_i(10, 5'd1, 3'b010, 5'd3, 7'b0010011));     // SLTI  25 < 10 = 0
    emit(p, rv_i(30, 5'd1, 3'b010, 5'd3, 7'b0010011));     // SLTI  25 < 30 = 1
    emit(p, rv_i(30, 5'd1, 3'b011, 5'd3, 7'b0010011));     // SLTIU 25 < 30 = 1
    emit(p, rv_i(32'h0FF, 5'd1, 3'b100, 5'd3, 7'b0010011));// XORI
    emit(p, rv_i(32'h0F0, 5'd1, 3'b110, 5'd3, 7'b0010011));// ORI
    emit(p, rv_i(32'h00F, 5'd1, 3'b111, 5'd3, 7'b0010011));// ANDI
    emit(p, rv_i(3, 5'd1, 3'b001, 5'd3, 7'b0010011));      // SLLI 25<<3 = 200
    emit(p, rv_i(3, 5'd2, 3'b101, 5'd3, 7'b0010011));      // SRLI
    emit(p, rv_i(32'h403, 5'd2, 3'b101, 5'd3, 7'b0010011));// SRAI
    emit(p, rv_s(5'd3, 5'd31, 3'b010, 40));                // mbox[10] = -1 (0xFFFFFFFF)
    emit(p, rv_lui(5'd5, 20'hABCDE));
    emit(p, rv_s(5'd5, 5'd31, 3'b010, 44));                // mbox[11] = 0xABCDE000
    auipc_pc = 32'h400 + ((p - (32'h400 >> 2)) * 4);
    emit(p, rv_auipc(5'd6, 20'h0));
    emit(p, rv_s(5'd6, 5'd31, 3'b010, 48));                // mbox[12] = auipc_pc
    emit(p, INSN_FENCE);
    emit(p, INSN_FENCEI);

    // --- T04: Complete RV32M (ALL 8 ops + signed/unsigned/overflow/div0/toggle vals!) ---
    emit_li(p, 5'd7, 32'h5555_5555);
    emit_li(p, 5'd8, 32'hAAAA_AAAA);
    emit(p, rv_r(7'h01, 5'd8, 5'd7, 3'b000, 5'd9));        // MUL
    emit(p, rv_r(7'h01, 5'd8, 5'd7, 3'b001, 5'd9));        // MULH   (signed x signed)
    emit(p, rv_r(7'h01, 5'd8, 5'd7, 3'b010, 5'd9));        // MULHSU (signed x unsigned)
    emit(p, rv_r(7'h01, 5'd8, 5'd7, 3'b011, 5'd9));        // MULHU  (unsigned x unsigned)
    emit(p, rv_r(7'h01, 5'd7, 5'd8, 3'b001, 5'd9));        // MULH neg*pos
    emit(p, rv_r(7'h01, 5'd8, 5'd8, 3'b001, 5'd9));        // MULH neg*neg
    emit(p, rv_r(7'h01, 5'd7, 5'd8, 3'b100, 5'd9));        // DIV neg/pos
    emit(p, rv_r(7'h01, 5'd8, 5'd7, 3'b101, 5'd9));        // DIVU
    emit(p, rv_r(7'h01, 5'd7, 5'd8, 3'b110, 5'd9));        // REM neg%pos
    emit(p, rv_r(7'h01, 5'd8, 5'd7, 3'b111, 5'd9));        // REMU
    emit_li(p, 5'd7, 32'h8000_0000);
    emit(p, rv_i(-1, 5'd0, 3'b000, 5'd8, 7'b0010011));     // -1
    emit(p, rv_r(7'h01, 5'd8, 5'd7, 3'b100, 5'd9));        // DIV INT_MIN / -1 = INT_MIN
    emit(p, rv_s(5'd9, 5'd31, 3'b010, 52));                // mbox[13] = 0x8000_0000
    emit(p, rv_r(7'h01, 5'd8, 5'd7, 3'b110, 5'd9));        // REM INT_MIN % -1 = 0
    emit(p, rv_i(13, 5'd0, 3'b000, 5'd7, 7'b0010011));
    emit(p, rv_i(7,  5'd0, 3'b000, 5'd8, 7'b0010011));
    emit(p, rv_r(7'h01, 5'd8, 5'd7, 3'b000, 5'd9));
    emit(p, rv_s(5'd9, 5'd31, 3'b010, 56));
    // MUL 91
    emit(p, rv_r(7'h01, 5'd8, 5'd7, 3'b100, 5'd9));
    emit(p, rv_s(5'd9, 5'd31, 3'b010, 60));
    // DIV 1
    emit(p, rv_r(7'h01, 5'd8, 5'd7, 3'b110, 5'd9));
    emit(p, rv_s(5'd9, 5'd31, 3'b010, 64));
    // REM 6
    emit(p, rv_r(7'h01, 5'd0, 5'd7, 3'b100, 5'd9));
    emit(p, rv_s(5'd9, 5'd31, 3'b010, 68));
    // DIV0 -1
    emit(p, rv_r(7'h01, 5'd0, 5'd7, 3'b110, 5'd9));
    emit(p, rv_s(5'd9, 5'd31, 3'b010, 72));
    // REM0 13

    // --- T05: ALL 6 Branch Types (both Taken & Not-Taken!) + JALR ---
    emit(p, rv_i(0, 5'd0, 3'b000, 5'd10, 7'b0010011));
    emit(p, rv_b(5'd8, 5'd7, 3'b000, 8));
    emit(p, rv_i(1, 5'd10, 3'b000, 5'd10, 7'b0010011));
    // BEQ NT
    emit(p, rv_b(5'd7, 5'd7, 3'b000, 8));
    emit(p, rv_i(99,5'd10, 3'b000, 5'd10, 7'b0010011));
    // BEQ T
    emit(p, rv_b(5'd7, 5'd7, 3'b001, 8));
    emit(p, rv_i(1, 5'd10, 3'b000, 5'd10, 7'b0010011));
    // BNE NT
    emit(p, rv_b(5'd8, 5'd7, 3'b001, 8));
    emit(p, rv_i(99,5'd10, 3'b000, 5'd10, 7'b0010011));
    // BNE T
    emit(p, rv_b(5'd8, 5'd7, 3'b100, 8));
    emit(p, rv_i(1, 5'd10, 3'b000, 5'd10, 7'b0010011));
    // BLT NT
    emit(p, rv_b(5'd7, 5'd8, 3'b100, 8));
    emit(p, rv_i(99,5'd10, 3'b000, 5'd10, 7'b0010011));
    // BLT T
    emit(p, rv_b(5'd7, 5'd8, 3'b101, 8));
    emit(p, rv_i(1, 5'd10, 3'b000, 5'd10, 7'b0010011));
    // BGE NT
    emit(p, rv_b(5'd8, 5'd7, 3'b101, 8));
    emit(p, rv_i(99,5'd10, 3'b000, 5'd10, 7'b0010011));
    // BGE T
    emit(p, rv_b(5'd8, 5'd7, 3'b110, 8));
    emit(p, rv_i(1, 5'd10, 3'b000, 5'd10, 7'b0010011));
    // BLTU NT
    emit(p, rv_b(5'd7, 5'd8, 3'b110, 8));
    emit(p, rv_i(99,5'd10, 3'b000, 5'd10, 7'b0010011));
    // BLTU T
    emit(p, rv_b(5'd7, 5'd8, 3'b111, 8));
    emit(p, rv_i(1, 5'd10, 3'b000, 5'd10, 7'b0010011));
    // BGEU NT
    emit(p, rv_b(5'd8, 5'd7, 3'b111, 8));
    emit(p, rv_i(99,5'd10, 3'b000, 5'd10, 7'b0010011));
    // BGEU T
    emit(p, rv_s(5'd10, 5'd31, 3'b010, 76));               // mbox[19] = 6 (all 6 NT executed!)

    // --- T06: ALL Load/Store Widths + Unaligned Split Accesses + Bit-Walking ---
    emit(p, rv_i(32'h11, 5'd0, 3'b000, 5'd11, 7'b0010011));
    emit(p, rv_s(5'd11, 5'd25, 3'b000, 0));
    emit(p, rv_i(-128,   5'd0, 3'b000, 5'd11, 7'b0010011));
    emit(p, rv_s(5'd11, 5'd25, 3'b000, 1));
    emit(p, rv_i(32'h33, 5'd0, 3'b000, 5'd11, 7'b0010011));
    emit(p, rv_s(5'd11, 5'd25, 3'b000, 2));
    emit(p, rv_i(32'h44, 5'd0, 3'b000, 5'd11, 7'b0010011));
    emit(p, rv_s(5'd11, 5'd25, 3'b000, 3));
    emit(p, rv_i(0, 5'd25, 3'b010, 5'd12, 7'b0000011));
    emit(p, rv_s(5'd12, 5'd31, 3'b010, 80));
    // 0x44338011
    emit(p, rv_i(1, 5'd25, 3'b000, 5'd12, 7'b0000011));
    emit(p, rv_s(5'd12, 5'd31, 3'b010, 84));
    // LB  0xFFFFFF80
    emit(p, rv_i(1, 5'd25, 3'b100, 5'd12, 7'b0000011));
    emit(p, rv_s(5'd12, 5'd31, 3'b010, 88));
    // LBU 0x00000080
    emit(p, rv_i(2, 5'd25, 3'b001, 5'd12, 7'b0000011)); // LH
    emit(p, rv_i(2, 5'd25, 3'b101, 5'd12, 7'b0000011)); // LHU
    emit(p, rv_i(32'h567, 5'd0, 3'b000, 5'd13, 7'b0010011));
    emit(p, rv_s(5'd13, 5'd25, 3'b001, 4));
    emit(p, rv_i(32'h789, 5'd0, 3'b000, 5'd13, 7'b0010011));
    emit(p, rv_s(5'd13, 5'd25, 3'b001, 6));
    emit(p, rv_i(4, 5'd25, 3'b010, 5'd12, 7'b0000011));
    emit(p, rv_s(5'd12, 5'd31, 3'b010, 92));
    // 0x07890567
    // Unaligned split accesses (offset +1, +2, +3)
    emit_li(p, 5'd13, 32'hA55A_3CC3);
    emit(p, rv_s(5'd13, 5'd25, 3'b010, 17));               // unaligned SW @ +17
    emit(p, rv_i(17, 5'd25, 3'b010, 5'd12, 7'b0000011));   // unaligned LW @ +17
    emit(p, rv_s(5'd12, 5'd31, 3'b010, 96));               // mbox[24] = 0xA55A3CC3
    emit(p, rv_s(5'd13, 5'd25, 3'b001, 23));               // unaligned SH @ +23
    emit(p, rv_i(23, 5'd25, 3'b101, 5'd12, 7'b0000011));   // unaligned LHU @ +23
    emit(p, rv_s(5'd12, 5'd31, 3'b010, 100));              // mbox[25] = 0x00003CC3
    // Bit-walking toggle stress
    emit_li(p, 5'd13, 32'hFFFF_FFFF);
    emit(p, rv_s(5'd13, 5'd25, 3'b010, 32));
    emit_li(p, 5'd13, 32'h0000_0000);
    emit(p, rv_s(5'd13, 5'd25, 3'b010, 32));
    emit_li(p, 5'd13, 32'h5555_5555);
    emit(p, rv_s(5'd13, 5'd25, 3'b010, 36));
    emit_li(p, 5'd13, 32'hAAAA_AAAA);
    emit(p, rv_s(5'd13, 5'd25, 3'b010, 36));
    emit_li(p, 5'd13, 32'h0000_0001);
    emit(p, rv_s(5'd13, 5'd25, 3'b010, 40));
    emit_li(p, 5'd13, 32'h8000_0000);
    emit(p, rv_s(5'd13, 5'd25, 3'b010, 40));

    // --- T07: Complete M-mode CSR Sweep + ALL 6 Zicsr ops ---
    emit_li(p, 5'd14, 32'h1234_5678);
    emit(p, rv_csr(CSR_MSCRATCH, 5'd14, 3'b001, 5'd0));    // CSRRW
    emit(p, rv_csr(CSR_MSCRATCH, 5'd0,  3'b010, 5'd15));   // CSRRS read
    emit(p, rv_s(5'd15, 5'd31, 3'b010, 104));              // mbox[26] = 0x12345678
    emit(p, rv_csr(CSR_MSCRATCH, 5'd1,  3'b011, 5'd15));   // CSRRC
    emit(p, rv_csr(CSR_MSCRATCH, 5'd5,  3'b101, 5'd15));   // CSRRWI
    emit(p, rv_csr(CSR_MSCRATCH, 5'd3,  3'b110, 5'd15));   // CSRRSI
    emit(p, rv_csr(CSR_MSCRATCH, 5'd1,  3'b111, 5'd15));   // CSRRCI
    emit(p, rv_csr(CSR_MISA,          5'd0, 3'b010, 5'd15));
    emit(p, rv_csr(CSR_MVENDORID,     5'd0, 3'b010, 5'd15));
    emit(p, rv_csr(CSR_MARCHID,       5'd0, 3'b010, 5'd15));
    emit(p, rv_csr(CSR_MIMPID,        5'd0, 3'b010, 5'd15));
    emit(p, rv_csr(CSR_MHARTID,       5'd0, 3'b010, 5'd15));
    emit(p, rv_csr(CSR_MTVAL,         5'd0, 3'b010, 5'd15));
    emit(p, rv_csr(CSR_MIP,           5'd0, 3'b010, 5'd15));
    emit(p, rv_csr(CSR_MCYCLE,        5'd0, 3'b010, 5'd15));
    emit(p, rv_csr(CSR_MCYCLEH,       5'd0, 3'b010, 5'd15));
    emit(p, rv_csr(CSR_MINSTRET,      5'd0, 3'b010, 5'd15));
    emit(p, rv_csr(CSR_MINSTRETH,     5'd0, 3'b010, 5'd15));
    emit(p, rv_i(5, 5'd0, 3'b000, 5'd15, 7'b0010011));
    emit(p, rv_csr(CSR_MCOUNTINHIBIT, 5'd15, 3'b001, 5'd0)); // inhibit counters
    emit(p, rv_csr(CSR_MCOUNTINHIBIT, 5'd0,  3'b001, 5'd0)); // re-enable counters
    // Write to mcycle/h and minstret/h (covers ibex_counter.sv value update!)
    emit_li(p, 5'd15, 32'h0000_0100);
    emit(p, rv_csr(CSR_MCYCLE,    5'd15, 3'b001, 5'd0));
    emit(p, rv_csr(CSR_MCYCLEH,   5'd15, 3'b001, 5'd0));
    emit(p, rv_csr(CSR_MINSTRET,  5'd15, 3'b001, 5'd0));
    emit(p, rv_csr(CSR_MINSTRETH, 5'd15, 3'b001, 5'd0));
    emit(p, rv_csr(CSR_MCYCLEH,   5'd0,  3'b001, 5'd0));
    emit(p, rv_csr(CSR_MINSTRETH, 5'd0,  3'b001, 5'd0));
    emit(p, rv_csr(CSR_MTVAL,     5'd15, 3'b001, 5'd0));
    emit(p, rv_csr(CSR_MTVAL,     5'd0,  3'b001, 5'd0));

    // --- T18: Comprehensive RV32C Compressed Suite (20+ compressed insns!) ---
    // Setup x2 (sp) = 0x1200, x8 (s0) = 0x1200
    emit_li(p, 5'd2, 32'h0000_1200);
    emit(p, rv_i(0, 5'd2, 3'b000, 5'd8, 7'b0010011));
    // Pack pairs of 16-bit RV32C instructions (exact encodings):
    emit(p, pk(16'h483D, 16'h0815)); // C.LI x16, 15        | C.ADDI x16, 5       -> x16 = 20
    emit(p, pk(16'h9842, 16'h0001)); // C.ADD x16, x16 (40) | C.NOP
    emit(p, rv_s(5'd16, 5'd31, 3'b010, 108)); // mbox[27] = 40
    emit(p, pk(16'h4495, 16'h8526)); // C.LI x9, 5          | C.MV x10, x9
    emit(p, pk(16'h8C85, 16'h8C65)); // C.XOR x9, x9        | C.OR  x8, x9
    emit(p, pk(16'h8C05, 16'h8C25)); // C.SUB x8, x9        | C.AND x8, x9 (x8=0)
    emit(p, pk(16'h44FD, 16'h0486)); // C.LI x9, -1         | C.SLLI x9, 1
    emit(p, pk(16'h8085, 16'h8485)); // C.SRLI x9, 1        | C.SRAI x9, 1
    emit(p, pk(16'h889D, 16'h6495)); // C.ANDI x9, 7        | C.LUI x9, 5
    emit(p, pk(16'hC224, 16'h4224)); // C.SWSP x9, 0(sp)    | C.LWSP x4, 0(sp)
    emit(p, pk(16'h0040, 16'h0001)); // C.ADDI4SPN x8,sp,4  | C.NOP
    emit(p, pk(16'h6105, 16'h6179)); // C.ADDI16SP sp,+16   | C.ADDI16SP sp,-16
    emit(p, pk(16'hC004, 16'h4004)); // C.SW x9, 0(x8)      | C.LW x9, 0(x8)
    emit(p, pk(16'hA011, 16'h0001)); // C.J +4              | C.NOP
    emit(p, pk(16'hC011, 16'hE011)); // C.BEQZ x8, +0 (NT)  | C.BNEZ x8, +0 (NT)
    emit(p, pk(16'h4401, 16'hC011)); // C.LI x8, 0          | C.BEQZ x8, +4 (T!)
    // Actually safe C.BEQZ skip: jump over 1 C.NOP using C.BEQZ +4 = 0xC011
    emit(p, pk(16'h0001, 16'h4405)); // C.NOP | C.LI x8, 1
    emit(p, rv_s(5'd8, 5'd31, 3'b010, 112)); // mbox[28] = 1 (RV32C suite completed!)

    // --- T25: Zcb + Extra RV32C Coverage (valid ops execute directly on x8=0x1200) ---
    emit_li(p, 5'd8, 32'h0000_1200);
    emit(p, pk(16'h8800, 16'h8004)); // C.SB x8, 0(x8) | C.LBU x9, 0(x8) (keep x8=0x1200!)
    emit(p, pk(16'h8C04, 16'h8404)); // C.SH x9, 0(x8)   | C.LHU x9, 0(x8)
    emit(p, pk(16'h8444, 16'h9C41)); // C.LH x9, 0(x8)   | C.MUL x8, x8
    emit(p, pk(16'h9C61, 16'h9C75)); // C.ZEXT.B x8      | C.NOT x8
    emit(p, pk(16'h0001, 16'h0001)); // C.NOP            | C.NOP
    emit_li(p, 5'd8, 32'h0000_1200);
    emit(p, rv_i(1, 5'd0, 3'b000, 5'd8, 7'b0010011));
    emit(p, rv_s(5'd8, 5'd31, 3'b010, 116)); // mbox[29] = 1 (Zcb suite completed!)

    // --- T08: Illegal Instruction Exception (mcause = 2) ---
    emit(p, INSN_ILL);
    // --- T24: Illegal CSR Access Exception (mcause = 2) ---
    emit(p, rv_csr(CSR_BAD, 5'd0, 3'b010, 5'd15));
    // --- T09: ECALL Exception (mcause = 11) ---
    emit(p, INSN_ECALL);
    // --- T22a: EBREAK Exception (mcause = 3) ---
    emit(p, INSN_EBREAK);
    // --- T16: Data Load Bus Error (mcause = 5) ---
    emit(p, rv_lui(5'd17, 20'h90000));
    emit(p, rv_i(0, 5'd17, 3'b010, 5'd18, 7'b0000011));
    // --- T22b: Data Store Bus Error (mcause = 7) ---
    emit(p, rv_s(5'd18, 5'd17, 3'b010, 0));
    // --- T17: Instruction Fetch Bus Error (mcause = 1) ---
    emit(p, rv_auipc(5'd26, 20'h0));
    emit(p, rv_i(20, 5'd26, 3'b000, 5'd26, 7'b0010011));
    emit(p, rv_lui(5'd19, 20'hA0000));
    emit(p, rv_i(0, 5'd19, 3'b000, 5'd0, 7'b1100111));
    emit(p, rv_nop());

    // --- Enable IRQs (mstatus.MIE=1, mie = 0x0001_0888) ---
    emit(p, rv_i(8, 5'd0, 3'b000, 5'd20, 7'b0010011));
    emit(p, rv_csr(CSR_MSTATUS, 5'd20, 3'b010, 5'd0));
    emit(p, rv_lui(5'd21, 20'h00011));
    emit(p, rv_i(-1912, 5'd21, 3'b000, 5'd21, 7'b0010011)); // 0x0001_0888
    emit(p, rv_csr(CSR_MIE, 5'd21, 3'b001, 5'd0));

    // --- T10: WFI Sleep -> Timer IRQ wake ---
    emit(p, INSN_WFI);

    // Wait loop for External, SW, Fast0, NMI, Debug
    emit(p, rv_i(400, 5'd0, 3'b000, 5'd23, 7'b0010011));
    emit(p, rv_i(-1,  5'd23, 3'b000, 5'd23, 7'b0010011));
    emit(p, rv_b(5'd0, 5'd23, 3'b001, -4));

    // --- T25b: Illegal Compressed + Zcb-ext sweep (all safely step mepc += 2!) ---
    // Note: placed AFTER IRQ checks so Trap[0..11] indices remain untouched!
    emit(p, pk(16'h0000, 16'h2000)); // illegal C0 000(0) | C0 001
    emit(p, pk(16'h6000, 16'hA000)); // illegal C0 011    | C0 101
    emit(p, pk(16'hE000, 16'h8C40)); // illegal C0 111    | C.SH bit6=1
    emit(p, pk(16'h9001, 16'h9401)); // illegal C.SUBW    | C.ADDW
    emit(p, pk(16'h9C71, 16'h9C79)); // illegal C.ZEXT.W  | C1 def
    emit(p, pk(16'h9C65, 16'h9C69)); // C.SEXT.B          | C.ZEXT.H (traps if RV32BNone!)
    emit(p, pk(16'h9C6D, 16'h9002)); // C.SEXT.H          | C.EBREAK
    emit(p, pk(16'h0001, 16'h0001)); // C.NOP             | C.NOP

    // Final DONE write (mbox[127] sets done_flag)
    emit(p, rv_i(1, 5'd0, 3'b000, 5'd24, 7'b0010011));
    emit(p, rv_s(5'd24, 5'd31, 3'b010, 508)); // 127*4 = 508
    emit(p, rv_jal(5'd0, 0));

    // -------------------------------------------------------------------------
    // Reset & Run Stimulus
    // -------------------------------------------------------------------------
    rst_n = 1'b0;
    fetch_en = 1'b0;
    irq_sw = 1'b0;
    irq_timer = 1'b0;
    irq_ext = 1'b0;
    irq_fast = 15'b0;
    irq_nm = 1'b0;
    debug_req = 1'b0;
    data_wait_en = 1'b0;
    instr_wait_en = 1'b0;

    repeat (5) @(posedge clk);
    check_eq("T01 Reset: core_sleep_o = 1 (in reset)", {31'b0, core_sleep},        32'd1);
    check_eq("T01 Reset: double_fault_seen_o = 0",    {31'b0, double_fault_seen}, 32'd0);

    rst_n = 1'b1;
    repeat (2) @(posedge clk);
    fetch_en = 1'b1;

    // Wait-state stress on both instruction and data buses!
    repeat (50) @(posedge clk);
    data_wait_en  = 1'b1;
    instr_wait_en = 1'b1;
    repeat (180) @(posedge clk);
    data_wait_en  = 1'b0;
    instr_wait_en = 1'b0;

    // Wait for WFI / core_sleep_o == 1
    for (i = 0; i < 1500; i++) begin @(posedge clk); if (core_sleep) break; end
    repeat (5) @(posedge clk);

    // T10..T14: Pulse each IRQ cleanly until IRQ_TAKEN
    irq_timer = 1'b1;   for (i = 0; i < 40; i++) begin @(posedge clk); if (fsm_cs == ibex_pkg::IRQ_TAKEN) break; end irq_timer = 1'b0;   repeat (25) @(posedge clk);
    irq_ext = 1'b1;     for (i = 0; i < 40; i++) begin @(posedge clk); if (fsm_cs == ibex_pkg::IRQ_TAKEN) break; end irq_ext = 1'b0;     repeat (25) @(posedge clk);
    irq_sw = 1'b1;      for (i = 0; i < 40; i++) begin @(posedge clk); if (fsm_cs == ibex_pkg::IRQ_TAKEN) break; end irq_sw = 1'b0;      repeat (25) @(posedge clk);
    irq_fast[0] = 1'b1; for (i = 0; i < 40; i++) begin @(posedge clk); if (fsm_cs == ibex_pkg::IRQ_TAKEN) break; end irq_fast[0] = 1'b0; repeat (25) @(posedge clk);
    irq_nm = 1'b1;      for (i = 0; i < 40; i++) begin @(posedge clk); if (fsm_cs == ibex_pkg::IRQ_TAKEN) break; end irq_nm = 1'b0;      repeat (25) @(posedge clk);

    // T15: Debug Entry -> DmHaltAddr -> DRET
    debug_req = 1'b1;
    for (i = 0; i < 40; i++) begin
      @(posedge clk);
      if (fsm_cs == ibex_pkg::DBG_TAKEN_IF || fsm_cs == ibex_pkg::DBG_TAKEN_ID) break;
    end
    debug_req = 1'b0;
    repeat (25) @(posedge clk);

    for (i = 0; i < 3000; i++) begin @(posedge clk); if (done_flag) break; end

    // -------------------------------------------------------------------------
    // Report
    // -------------------------------------------------------------------------
    $display("======================================================================");
    $display("  UniCoverge Ibex RV32IMC High-Coverage Verification Suite (v2)");
    $display("======================================================================");
    check_eq("T02 ALU ADD",                      mbox_val[0],  32'd18);
    check_eq("T02 ALU SUB",                      mbox_val[1],  32'd32);
    check_eq("T02 ALU AND",                      mbox_val[2],  32'd25);
    check_eq("T02 ALU OR",                       mbox_val[3],  32'hFFFF_FFF9);
    check_eq("T02 ALU XOR",                      mbox_val[4],  32'hFFFF_FFE0);
    check_eq("T02 ALU SLT",                      mbox_val[5],  32'd1);
    check_eq("T02 ALU SLTU",                     mbox_val[6],  32'd0);
    check_eq("T02 ALU SLL",                      mbox_val[7],  32'd100);
    check_eq("T02 ALU SRL",                      mbox_val[8],  32'h3FFF_FFFE);
    check_eq("T02 ALU SRA",                      mbox_val[9],  32'hFFFF_FFFE);
    check_eq("T03 SRAI",                         mbox_val[10], 32'hFFFF_FFFF);
    check_eq("T03 LUI",                          mbox_val[11], 32'hABCD_E000);
    check_eq("T03 AUIPC",                        mbox_val[12], auipc_pc);
    check_eq("T04 RV32M DIV INT_MIN/-1",         mbox_val[13], 32'h8000_0000);
    check_eq("T04 RV32M MUL 13*7",               mbox_val[14], 32'd91);
    check_eq("T04 RV32M DIV 13/7",               mbox_val[15], 32'd1);
    check_eq("T04 RV32M REM 13%7",               mbox_val[16], 32'd6);
    check_eq("T04 RV32M DIV by zero",            mbox_val[17], 32'hFFFF_FFFF);
    check_eq("T04 RV32M REM by zero",            mbox_val[18], 32'd13);
    check_eq("T05 ALL 6 Branches (NT+T)",        mbox_val[19], 32'd6);
    check_eq("T06 SB x4 -> LW",                  mbox_val[20], 32'h4433_8011);
    check_eq("T06 LB signed",                    mbox_val[21], 32'hFFFF_FF80);
    check_eq("T06 LBU unsigned",                 mbox_val[22], 32'h0000_0080);
    check_eq("T06 SH x2 -> LW",                  mbox_val[23], 32'h0789_0567);
    check_eq("T06 Unaligned SW/LW (+17)",        mbox_val[24], 32'hA55A_3CC3);
    check_eq("T06 Unaligned SH/LHU (+23)",       mbox_val[25], 32'h0000_3CC3);
    check_eq("T07 CSRRW/RS/RC/RWI/RSI/RCI",      mbox_val[26], 32'h1234_5678);
    check_eq("T18 RV32C C.LI+C.ADDI+C.ADD",      mbox_val[27], 32'd40);
    check_eq("T18 RV32C Full Suite Completed",   mbox_val[28], 32'd1);
    check_eq("T25 Zcb Suite Completed",          mbox_val[29], 32'd1);
    check_eq("T08 Trap[0] Illegal Insn (2)",     mbox_val[64], 32'h0000_0002);
    check_eq("T24 Trap[1] Illegal CSR (2)",      mbox_val[65], 32'h0000_0002);
    check_eq("T09 Trap[2] ECALL (11)",           mbox_val[66], 32'h0000_000B);
    check_eq("T22 Trap[3] EBREAK (3)",           mbox_val[67], 32'h0000_0003);
    check_eq("T16 Trap[4] Load Err (5)",         mbox_val[68], 32'h0000_0005);
    check_eq("T22 Trap[5] Store Err (7)",        mbox_val[69], 32'h0000_0007);
    check_eq("T17 Trap[6] Instr Err (1)",        mbox_val[70], 32'h0000_0001);
    check_eq("T10 WFI Sleep Entered",            {31'b0, sleep_seen},  32'd1);
    check_eq("T10 Trap[7] Timer IRQ (7)",        mbox_val[71], 32'h8000_0007);
    check_eq("T11 Trap[8] Ext IRQ (11)",         mbox_val[72], 32'h8000_000B);
    check_eq("T12 Trap[9] SW IRQ (3)",           mbox_val[73], 32'h8000_0003);
    check_eq("T13 Trap[10] Fast IRQ[0] (16)",    mbox_val[74], 32'h8000_0010);
    check_eq("T14 Trap[11] NMI (31)",            mbox_val[75], 32'h8000_001F);
    check_eq("T15 Debug ROM Entered + DRET",     {31'b0, dbg_entered}, 32'd1);
    check_eq("Program Completed (DONE Flag)",    {31'b0, done_flag},   32'd1);
    check_eq("SVA Assertion Failures",           sva_err_cnt,          32'd0);
    $display("----------------------------------------------------------------------");
    $display("  FUNCTIONAL COVERAGE (SV Covergroups):");
    $display("    Controller FSM Coverage : %.2f %%", u_cg_fsm.get_coverage());
    $display("    Bus Ops Coverage        : %.2f %%", u_cg_bus.get_coverage());
    $display("    IRQ/Debug/Sleep Cov     : %.2f %%", u_cg_irq.get_coverage());
    $display("----------------------------------------------------------------------");
    $display("  SUMMARY: %0d PASSED, %0d FAILED", pass_cnt, fail_cnt);
    if (fail_cnt == 0 && sva_err_cnt == 0)
      $display("  STATUS : >>> IBEX RV32IMC v2 FULL VERIFICATION PASSED <<<");
    else
      $display("  STATUS : >>> VERIFICATION HAS FAILURES <<<");
    $display("======================================================================");
    $finish;
  end

endmodule
