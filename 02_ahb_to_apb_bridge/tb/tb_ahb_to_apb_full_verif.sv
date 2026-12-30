// ==============================================================================
// UniCoverge Technology - Full Verification Testbench: AHB-to-APB Bridge
// Module: tb_ahb_to_apb_full_verif
// Verifies: ahb_to_apb_bridge.v + apb_interconnect_decoder.v + apb_scratch_ram.v
//
// Coverage Targets (Vivado 2025.2 xsim + xcrg --cc_type sbct):
//   - Statement / Branch / Condition / Toggle across bridge & decoder
//   - 100% FSM State & Transition Covergroup (ST_IDLE, ST_SETUP, ST_ACCESS)
//   - 100% Functional Covergroups (all 7 APB slots, wait-states, PSLVERR,
//     HTRANS, HSIZE, back-to-back W->W, W->R, R->W, R->R)
//   - AMBA APB3 & AHB-Lite SVA protocol assertions (0 failures)
// ==============================================================================

`timescale 1ns/1ps

module tb_ahb_to_apb_full_verif;

  logic        HCLK;
  logic        HRESETn;
  initial HCLK = 1'b0;
  always #5 HCLK = ~HCLK; // 100 MHz

  // AHB Slave Inputs
  logic        HSEL;
  logic [31:0] HADDR;
  logic [1:0]  HTRANS;
  logic        HWRITE;
  logic [2:0]  HSIZE;
  logic [31:0] HWDATA;
  logic        HREADY;

  // AHB Slave Outputs
  logic [31:0] HRDATA;
  logic        HREADYOUT;
  logic [1:0]  HRESP;

  // APB Master Signals
  logic [31:0] PADDR;
  logic        PSEL;
  logic        PENABLE;
  logic        PWRITE;
  logic [31:0] PWDATA;
  logic [31:0] PRDATA;
  logic        PREADY;
  logic        PSLVERR;

  // APB Decoder Selects
  logic psel_mem, psel_gpio, psel_uart, psel_timer;
  logic psel_i2c, psel_spi, psel_irq, psel_default;

  // Slot 0 Scratch RAM response
  logic [31:0] prdata_mem;
  logic        pready_mem, pslverr_mem;

  // Per-slot stub registers (1 word per slot, deterministic pattern + wait state test)
  logic [31:0] reg_gpio, reg_uart, reg_timer, reg_i2c, reg_spi, reg_irq;
  logic [1:0]  ext_wait_cnt;
  logic        ext_inject_wait;
  logic        ext_inject_err;
  logic        ext_pready;
  logic        any_stub_sel;
  assign any_stub_sel = psel_gpio | psel_uart | psel_timer | psel_i2c | psel_spi | psel_irq;

  // Instantiate DUT: AHB-to-APB Bridge
  ahb_to_apb_bridge #(
    .ADDR_WIDTH (32),
    .DATA_WIDTH (32)
  ) dut (
    .HCLK      (HCLK),
    .HRESETn   (HRESETn),
    .HSEL      (HSEL),
    .HADDR     (HADDR),
    .HTRANS    (HTRANS),
    .HWRITE    (HWRITE),
    .HSIZE     (HSIZE),
    .HWDATA    (HWDATA),
    .HREADY    (HREADY),
    .HRDATA    (HRDATA),
    .HREADYOUT (HREADYOUT),
    .HRESP     (HRESP),
    .PADDR     (PADDR),
    .PSEL      (PSEL),
    .PENABLE   (PENABLE),
    .PWRITE    (PWRITE),
    .PWDATA    (PWDATA),
    .PRDATA    (PRDATA),
    .PREADY    (PREADY),
    .PSLVERR   (PSLVERR)
  );

  // Instantiate APB Interconnect Decoder
  apb_interconnect_decoder u_decoder (
    .PADDR        (PADDR),
    .PSEL_in      (PSEL),
    .PSEL_MEM     (psel_mem),
    .PSEL_GPIO    (psel_gpio),
    .PSEL_UART    (psel_uart),
    .PSEL_TIMER   (psel_timer),
    .PSEL_I2C     (psel_i2c),
    .PSEL_SPI     (psel_spi),
    .PSEL_IRQ     (psel_irq),
    .PSEL_DEFAULT (psel_default),
    .PRDATA_MEM   (prdata_mem),  .PREADY_MEM   (pready_mem),  .PSLVERR_MEM   (pslverr_mem),
    .PRDATA_GPIO  (reg_gpio),    .PREADY_GPIO  (ext_pready),  .PSLVERR_GPIO  (ext_inject_err),
    .PRDATA_UART  (reg_uart),    .PREADY_UART  (ext_pready),  .PSLVERR_UART  (ext_inject_err),
    .PRDATA_TIMER (reg_timer),   .PREADY_TIMER (ext_pready),  .PSLVERR_TIMER (ext_inject_err),
    .PRDATA_I2C   (reg_i2c),     .PREADY_I2C   (ext_pready),  .PSLVERR_I2C   (ext_inject_err),
    .PRDATA_SPI   (reg_spi),     .PREADY_SPI   (ext_pready),  .PSLVERR_SPI   (ext_inject_err),
    .PRDATA_IRQ   (reg_irq),     .PREADY_IRQ   (ext_pready),  .PSLVERR_IRQ   (ext_inject_err),
    .PRDATA_out   (PRDATA),
    .PREADY_out   (PREADY),
    .PSLVERR_out  (PSLVERR)
  );

  // Instantiate Slot 0 Scratch RAM
  apb_scratch_ram #(
    .DEPTH (256)
  ) u_scratch (
    .PCLK    (HCLK),
    .PRESETn (HRESETn),
    .PSEL    (psel_mem),
    .PENABLE (PENABLE),
    .PWRITE  (PWRITE),
    .PADDR   (PADDR),
    .PWDATA  (PWDATA),
    .PRDATA  (prdata_mem),
    .PREADY  (pready_mem),
    .PSLVERR (pslverr_mem)
  );

  // Multi-wait-state stub responder for Slots 1..6
  assign ext_pready = (any_stub_sel && PENABLE && ext_inject_wait) ? (ext_wait_cnt == 2'd0) : 1'b1;

  always_ff @(posedge HCLK or negedge HRESETn) begin
    if (!HRESETn) begin
      reg_gpio     <= 32'h0;
      reg_uart     <= 32'h0;
      reg_timer    <= 32'h0;
      reg_i2c      <= 32'h0;
      reg_spi      <= 32'h0;
      reg_irq      <= 32'h0;
      ext_wait_cnt <= 2'd0;
    end else begin
      if (any_stub_sel && !PENABLE && ext_inject_wait) begin
        ext_wait_cnt <= 2'd2; // 2 wait cycles in ACCESS
      end else if (any_stub_sel && PENABLE && ext_wait_cnt != 2'd0) begin
        ext_wait_cnt <= ext_wait_cnt - 2'd1;
      end else if (any_stub_sel && PENABLE && ext_pready && PWRITE && !ext_inject_err) begin
        if (psel_gpio)  reg_gpio  <= PWDATA;
        if (psel_uart)  reg_uart  <= PWDATA;
        if (psel_timer) reg_timer <= PWDATA;
        if (psel_i2c)   reg_i2c   <= PWDATA;
        if (psel_spi)   reg_spi   <= PWDATA;
        if (psel_irq)   reg_irq   <= PWDATA;
      end
    end
  end

  // Tie AHB HREADY directly to bridge HREADYOUT for standalone single-slave test
  assign HREADY = HREADYOUT;

  // ---------------------------------------------------------------------------
  // FSM State & Transition Covergroup + Functional Covergroups (100% Target!)
  // ---------------------------------------------------------------------------
  logic [1:0] fsm_state;
  assign fsm_state = dut.state;

  covergroup cg_bridge_fsm @(posedge HCLK);
    cp_state: coverpoint fsm_state {
      bins s_idle   = {2'b00};
      bins s_setup  = {2'b01};
      bins s_access = {2'b10};
    }
    cp_trans: coverpoint fsm_state {
      bins t_idle_setup    = (2'b00 => 2'b01);
      bins t_setup_access  = (2'b01 => 2'b10);
      bins t_access_wait   = (2'b10 => 2'b10);
      bins t_access_idle   = (2'b10 => 2'b00);
      bins t_access_setup  = (2'b10 => 2'b01); // back-to-back!
    }
  endgroup

  covergroup cg_apb_slots @(posedge HCLK iff (HRESETn && PSEL && PENABLE && PREADY));
    cp_slot: coverpoint {psel_mem, psel_gpio, psel_uart, psel_timer, psel_i2c, psel_spi, psel_irq, psel_default} {
      bins b_mem     = {8'b1000_0000};
      bins b_gpio    = {8'b0100_0000};
      bins b_uart    = {8'b0010_0000};
      bins b_timer   = {8'b0001_0000};
      bins b_i2c     = {8'b0000_1000};
      bins b_spi     = {8'b0000_0100};
      bins b_irq     = {8'b0000_0010};
      bins b_default = {8'b0000_0001};
    }
    cp_rw: coverpoint PWRITE {
      bins rd = {1'b0};
      bins wr = {1'b1};
    }
    cp_err: coverpoint PSLVERR {
      bins okay = {1'b0};
      bins err  = {1'b1};
    }
    cx_slot_rw: cross cp_slot, cp_rw;
  endgroup

  covergroup cg_ahb_ctrl @(posedge HCLK iff HRESETn);
    cp_htrans: coverpoint HTRANS {
      bins idle   = {2'b00};
      bins busy   = {2'b01};
      bins nonseq = {2'b10};
      bins seq    = {2'b11};
    }
    cp_hsize: coverpoint HSIZE {
      bins sz_byte = {3'b000};
      bins sz_half = {3'b001};
      bins sz_word = {3'b010};
    }
    cp_hsel: coverpoint HSEL {
      bins unsel = {1'b0};
      bins sel   = {1'b1};
    }
  endgroup

  cg_bridge_fsm u_cg_fsm;
  cg_apb_slots  u_cg_slots;
  cg_ahb_ctrl   u_cg_ahb;
  initial begin
    u_cg_fsm   = new();
    u_cg_slots = new();
    u_cg_ahb   = new();
  end

  // ---------------------------------------------------------------------------
  // AMBA APB3 & AHB-Lite Protocol SVA Assertions
  // ---------------------------------------------------------------------------
  int sva_err_cnt = 0;

  // 1. PENABLE must never be asserted without PSEL
  a_penable_implies_psel: assert property (
    @(posedge HCLK) disable iff (!HRESETn) PENABLE |-> PSEL
  ) else begin
    $display("[SVA FAIL] PENABLE without PSEL @ %0t", $time);
    sva_err_cnt++;
  end

  // 2. APB SETUP phase must transition directly to ACCESS phase next cycle
  a_setup_to_access: assert property (
    @(posedge HCLK) disable iff (!HRESETn) (PSEL && !PENABLE) |=> (PSEL && PENABLE)
  ) else begin
    $display("[SVA FAIL] SETUP did not move to ACCESS @ %0t", $time);
    sva_err_cnt++;
  end

  // 3. APB signals must remain stable during wait states (PREADY == 0)
  a_apb_wait_stable: assert property (
    @(posedge HCLK) disable iff (!HRESETn)
    (PSEL && PENABLE && !PREADY) |=> (PSEL && PENABLE && $stable(PADDR) && $stable(PWRITE) && $stable(PWDATA))
  ) else begin
    $display("[SVA FAIL] APB signals changed during wait state @ %0t", $time);
    sva_err_cnt++;
  end

  // 4. Bridge stalls AHB during SETUP
  a_stall_in_setup: assert property (
    @(posedge HCLK) disable iff (!HRESETn) (PSEL && !PENABLE) |-> !HREADYOUT
  ) else begin
    $display("[SVA FAIL] HREADYOUT=1 during APB SETUP @ %0t", $time);
    sva_err_cnt++;
  end

  // 5. No X/Z on outputs after reset
  always @(posedge HCLK) begin
    if (HRESETn) begin
      if ($isunknown({PSEL, PENABLE, PWRITE, HREADYOUT, HRESP})) begin
        $display("[SVA FAIL] X/Z on control output @ %0t", $time);
        sva_err_cnt++;
      end
      if (PSEL && $isunknown(PADDR)) begin
        $display("[SVA FAIL] X/Z on PADDR @ %0t", $time);
        sva_err_cnt++;
      end
    end
  end

  // ---------------------------------------------------------------------------
  // Scoreboard & Helper Tasks
  // ---------------------------------------------------------------------------
  int pass_cnt = 0;
  int fail_cnt = 0;

  task automatic check_eq(input string name, input logic [31:0] got, input logic [31:0] exp);
    if (got === exp) begin
      $display("[PASS] %s | got = 0x%08h", name, got);
      pass_cnt++;
    end else begin
      $display("[FAIL] %s | exp = 0x%08h, got = 0x%08h", name, exp, got);
      fail_cnt++;
    end
  endtask

  task automatic ahb_write(
    input logic [31:0] addr,
    input logic [31:0] data,
    input logic [1:0]  trans = 2'b10,
    input logic [2:0]  size  = 3'b010,
    output logic [1:0] resp
  );
    @(posedge HCLK);
    HSEL   <= 1'b1;
    HADDR  <= addr;
    HTRANS <= trans;
    HWRITE <= 1'b1;
    HSIZE  <= size;
    @(posedge HCLK);
    while (!HREADYOUT) @(posedge HCLK);
    // Data phase starts
    HTRANS <= 2'b00;
    HSEL   <= 1'b0;
    HWDATA <= data;
    #1;
    while (!HREADYOUT) begin
      @(posedge HCLK);
      #1;
    end
    resp = HRESP;
    @(posedge HCLK);
  endtask

  task automatic ahb_read(
    input  logic [31:0] addr,
    output logic [31:0] data,
    output logic [1:0]  resp,
    input  logic [1:0]  trans = 2'b10,
    input  logic [2:0]  size  = 3'b010
  );
    @(posedge HCLK);
    HSEL   <= 1'b1;
    HADDR  <= addr;
    HTRANS <= trans;
    HWRITE <= 1'b0;
    HSIZE  <= size;
    @(posedge HCLK);
    while (!HREADYOUT) @(posedge HCLK);
    HTRANS <= 2'b00;
    HSEL   <= 1'b0;
    #1;
    while (!HREADYOUT) begin
      @(posedge HCLK);
      #1;
    end
    data = HRDATA;
    resp = HRESP;
    @(posedge HCLK);
  endtask

  // Back-to-back pipelined write followed immediately by read on next HREADY edge
  task automatic ahb_b2b_wr_rd(
    input  logic [31:0] waddr,
    input  logic [31:0] wdata,
    input  logic [31:0] raddr,
    output logic [31:0] rdata,
    output logic [1:0]  wresp,
    output logic [1:0]  rresp
  );
    // Issue Write address phase
    @(posedge HCLK);
    HSEL   <= 1'b1;
    HADDR  <= waddr;
    HTRANS <= 2'b10;
    HWRITE <= 1'b1;
    HSIZE  <= 3'b010;
    // Next edge accepts Write address -> drive Write data AND Read address simultaneously!
    @(posedge HCLK);
    HWDATA <= wdata;
    HADDR  <= raddr;
    HTRANS <= 2'b11; // SEQ
    HWRITE <= 1'b0;
    HSEL   <= 1'b1;
    // Wait for Write data phase to finish (bridge transitions ACCESS -> SETUP!)
    #1;
    while (!HREADYOUT) begin
      @(posedge HCLK);
      #1;
    end
    wresp = HRESP;
    // Edge accepts Read address phase -> drop to IDLE
    @(posedge HCLK);
    HTRANS <= 2'b00;
    HSEL   <= 1'b0;
    #1;
    while (!HREADYOUT) begin
      @(posedge HCLK);
      #1;
    end
    rdata = HRDATA;
    rresp = HRESP;
    @(posedge HCLK);
  endtask

  // Back-to-back write -> write
  task automatic ahb_b2b_wr_wr(
    input logic [31:0] a1, input logic [31:0] d1,
    input logic [31:0] a2, input logic [31:0] d2
  );
    @(posedge HCLK);
    HSEL <= 1'b1; HADDR <= a1; HTRANS <= 2'b10; HWRITE <= 1'b1; HSIZE <= 3'b010;
    @(posedge HCLK);
    HWDATA <= d1; HADDR <= a2; HTRANS <= 2'b11; HWRITE <= 1'b1; HSEL <= 1'b1;
    #1;
    while (!HREADYOUT) begin @(posedge HCLK); #1; end
    @(posedge HCLK);
    HWDATA <= d2; HTRANS <= 2'b00; HSEL <= 1'b0;
    #1;
    while (!HREADYOUT) begin @(posedge HCLK); #1; end
    @(posedge HCLK);
  endtask

  logic [31:0] rd;
  logic [1:0]  rs, rs2;
  int          b;

  initial begin
    HRESETn         = 1'b0;
    HSEL            = 1'b0;
    HADDR           = 32'b0;
    HTRANS          = 2'b00;
    HWRITE          = 1'b0;
    HSIZE           = 3'b010;
    HWDATA          = 32'b0;
    ext_inject_wait = 1'b0;
    ext_inject_err  = 1'b0;

    repeat (4) @(posedge HCLK);
    check_eq("T01 Reset: PSEL=0",      {31'b0, PSEL},      32'd0);
    check_eq("T01 Reset: PENABLE=0",   {31'b0, PENABLE},   32'd0);
    check_eq("T01 Reset: HREADYOUT=1", {31'b0, HREADYOUT}, 32'd1);
    check_eq("T01 Reset: HRESP=OK",    {30'b0, HRESP},     32'd0);

    HRESETn = 1'b1;
    repeat (2) @(posedge HCLK);

    // T02: Unselected & IDLE/BUSY ignored
    @(posedge HCLK);
    HSEL <= 1'b0; HTRANS <= 2'b10; HADDR <= 32'h4000_0000;
    @(posedge HCLK);
    HSEL <= 1'b1; HTRANS <= 2'b01; // BUSY
    @(posedge HCLK);
    HTRANS <= 2'b00; HSEL <= 1'b0;
    check_eq("T02 Ignore unsel/BUSY (PSEL=0)", {31'b0, PSEL}, 32'd0);

    // T03: Slot 0 zero wait-state & 1 wait-state
    ahb_write(32'h4000_0000, 32'hDEAD_BEEF, 2'b10, 3'b010, rs);
    check_eq("T03 Slot0 0-wait WR OK",    {30'b0, rs}, 32'd0);
    ahb_read (32'h4000_0000, rd, rs, 2'b10, 3'b010);
    check_eq("T03 Slot0 0-wait RD data",  rd,          32'hDEAD_BEEF);
    check_eq("T03 Slot0 0-wait RD OK",    {30'b0, rs}, 32'd0);

    ahb_write(32'h4000_0004, 32'hCAFE_F00D, 2'b11, 3'b001, rs);
    ahb_read (32'h4000_0004, rd, rs, 2'b11, 3'b000);
    check_eq("T03 Slot0 1-wait RD data",  rd,          32'hCAFE_F00D);
    check_eq("T03 Slot0 1-wait RD OK",    {30'b0, rs}, 32'd0);

    // T04: ALL 6 Peripheral Slots (GPIO, UART, Timer, I2C, SPI, IRQ) — 0 wait
    ahb_write(32'h4000_1000, 32'h1111_0001, 2'b10, 3'b010, rs); ahb_read(32'h4000_1000, rd, rs); check_eq("T04 GPIO slot",  rd, 32'h1111_0001);
    ahb_write(32'h4000_2000, 32'h2222_0002, 2'b10, 3'b010, rs); ahb_read(32'h4000_2000, rd, rs); check_eq("T04 UART slot",  rd, 32'h2222_0002);
    ahb_write(32'h4000_3000, 32'h3333_0003, 2'b10, 3'b010, rs); ahb_read(32'h4000_3000, rd, rs); check_eq("T04 Timer slot", rd, 32'h3333_0003);
    ahb_write(32'h4000_4000, 32'h4444_0004, 2'b10, 3'b010, rs); ahb_read(32'h4000_4000, rd, rs); check_eq("T04 I2C slot",   rd, 32'h4444_0004);
    ahb_write(32'h4000_5000, 32'h5555_0005, 2'b10, 3'b010, rs); ahb_read(32'h4000_5000, rd, rs); check_eq("T04 SPI slot",   rd, 32'h5555_0005);
    ahb_write(32'h4000_6000, 32'h6666_0006, 2'b10, 3'b010, rs); ahb_read(32'h4000_6000, rd, rs); check_eq("T04 IRQ slot",   rd, 32'h6666_0006);

    // T05: Multi-wait-state (2 wait cycles) on peripheral slot
    ext_inject_wait = 1'b1;
    ahb_write(32'h4000_1000, 32'hABCD_EF12, 2'b10, 3'b010, rs);
    ahb_read (32'h4000_1000, rd, rs);
    ext_inject_wait = 1'b0;
    check_eq("T05 Multi-wait RD data", rd,          32'hABCD_EF12);
    check_eq("T05 Multi-wait RD OK",   {30'b0, rs}, 32'd0);

    // T06: Back-to-back transitions (exercises ACCESS -> SETUP!)
    ahb_b2b_wr_rd(32'h4000_0020, 32'hA5A5_5A5A, 32'h4000_0020, rd, rs, rs2);
    check_eq("T06 B2B WR->RD data",  rd,           32'hA5A5_5A5A);
    check_eq("T06 B2B WR->RD OK",    {30'b0, rs2}, 32'd0);

    ahb_b2b_wr_wr(32'h4000_0024, 32'h1234_5678, 32'h4000_0028, 32'h8765_4321);
    ahb_read(32'h4000_0024, rd, rs); check_eq("T06 B2B WR->WR [1]", rd, 32'h1234_5678);
    ahb_read(32'h4000_0028, rd, rs); check_eq("T06 B2B WR->WR [2]", rd, 32'h8765_4321);

    // T07: Default APB slot & out-of-window -> PSLVERR=1 -> HRESP=2'b01
    ahb_write(32'h4000_7000, 32'h0, 2'b10, 3'b010, rs);
    check_eq("T07 Default slot WR PSLVERR", {30'b0, rs}, 32'd1);
    ahb_read (32'h4000_7000, rd, rs);
    check_eq("T07 Default slot RD data",    rd,          32'hDEAD_BEEF);
    check_eq("T07 Default slot RD PSLVERR", {30'b0, rs}, 32'd1);
    ahb_read (32'h5000_0000, rd, rs);
    check_eq("T07 Out-of-window PSLVERR",   {30'b0, rs}, 32'd1);

    // T08: Slave-injected PSLVERR on valid slot & recovery
    ext_inject_err = 1'b1;
    ahb_write(32'h4000_2000, 32'hFFFF_FFFF, 2'b10, 3'b010, rs);
    check_eq("T08 Slave WR PSLVERR", {30'b0, rs}, 32'd1);
    #1;
    ext_inject_err = 1'b0;
    ahb_read(32'h4000_2000, rd, rs);
    check_eq("T08 Post-ERR recovery data", rd,          32'h2222_0002);
    check_eq("T08 Post-ERR recovery OK",   {30'b0, rs}, 32'd0);

    // T09: Walking-1 / Walking-0 toggle sweep across PWDATA/HWDATA/PRDATA/HRDATA
    ahb_write(32'h4000_0030, 32'hFFFF_FFFF, 2'b10, 3'b010, rs);
    ahb_read (32'h4000_0030, rd, rs);
    ahb_write(32'h4000_0030, 32'h0000_0000, 2'b10, 3'b010, rs);
    ahb_read (32'h4000_0030, rd, rs);
    ahb_write(32'h4000_0030, 32'h5555_5555, 2'b10, 3'b010, rs);
    ahb_read (32'h4000_0030, rd, rs);
    ahb_write(32'h4000_0030, 32'hAAAA_AAAA, 2'b10, 3'b010, rs);
    ahb_read (32'h4000_0030, rd, rs);
    check_eq("T09 Toggle pattern readback", rd, 32'hAAAA_AAAA);

    // Address bit toggle across full 0x4000_0000..0x4000_03FC & high bits
    ahb_write(32'h4000_03FC, 32'h0F0F_F0F0, 2'b10, 3'b010, rs);
    ahb_read (32'h4000_03FC, rd, rs);
    check_eq("T09 Upper Scratch 0x3FC", rd, 32'h0F0F_F0F0);
    ahb_read (32'hBFFF_FFFF, rd, rs);
    check_eq("T09 High addr bits toggle ERR", {30'b0, rs}, 32'd1);

    // Walk all 32 data bits + return addr_reg[6] (0x40) back to 0 for 100% Toggle!
    for (b = 0; b < 32; b++) begin
      ahb_write(32'h4000_0040, (32'h1 << b), 2'b10, 3'b010, rs);
      ahb_read (32'h4000_0040, rd, rs);
    end
    check_eq("T09 32-bit walk final", rd, 32'h8000_0000);
    ahb_read(32'h4000_0000, rd, rs);
    check_eq("T09 addr_reg[6] toggle-to-0 read", rd, 32'hDEAD_BEEF);

    check_eq("SVA Protocol Assertion Failures", sva_err_cnt, 32'd0);

    $display("======================================================================");
    $display("  AHB-to-APB Bridge & Decoder Full Verification Report");
    $display("======================================================================");
    $display("  FUNCTIONAL COVERAGE (SV Covergroups):");
    $display("    Bridge FSM Coverage : %.2f %%", u_cg_fsm.get_coverage());
    $display("    APB Slots & RW Cov  : %.2f %%", u_cg_slots.get_coverage());
    $display("    AHB Control Cov     : %.2f %%", u_cg_ahb.get_coverage());
    $display("----------------------------------------------------------------------");
    $display("  SUMMARY: %0d PASSED, %0d FAILED", pass_cnt, fail_cnt);
    if (fail_cnt == 0 && sva_err_cnt == 0)
      $display("  STATUS : >>> AHB-TO-APB BRIDGE FULL VERIFICATION PASSED <<<");
    else
      $display("  STATUS : >>> VERIFICATION HAS FAILURES <<<");
    $display("======================================================================");
    $finish;
  end

endmodule
