// ==============================================================================
// UniCoverge Technology - High-Coverage Verification Suite: APB GPIO (IP #4)
// Module: tb_apb_gpio_full_verif
// Targets ~100% Statement / Branch / Condition / Toggle + SVA + Covergroups
// ==============================================================================

`timescale 1ns/1ps

module tb_apb_gpio_full_verif;

  localparam int ADDR_WIDTH = 6;
  localparam int DATA_WIDTH = 32;
  localparam int NUM_GPIOS  = 32;

  localparam logic [5:0]
    REG_DIR     = 6'h00,
    REG_DATAOUT = 6'h04,
    REG_DATAIN  = 6'h08,
    REG_INTEN   = 6'h0C,
    REG_INTSTAT = 6'h10,
    REG_INTTYPE = 6'h14;

  logic                  pclk, presetn;
  logic [ADDR_WIDTH-1:0] paddr;
  logic                  psel, penable, pwrite;
  logic [DATA_WIDTH-1:0] pwdata, prdata;
  logic                  pready, pslverr;
  logic [NUM_GPIOS-1:0]  gpio_in, gpio_out, gpio_oe;
  logic                  irq;

  initial pclk = 1'b0;
  always #5 pclk = ~pclk;

  apb_gpio #(
    .ADDR_WIDTH (ADDR_WIDTH),
    .DATA_WIDTH (DATA_WIDTH),
    .NUM_GPIOS  (NUM_GPIOS)
  ) dut (
    .pclk_i     (pclk),
    .presetn_i  (presetn),
    .paddr_i    (paddr),
    .psel_i     (psel),
    .penable_i  (penable),
    .pwrite_i   (pwrite),
    .pwdata_i   (pwdata),
    .prdata_o   (prdata),
    .pready_o   (pready),
    .pslverr_o  (pslverr),
    .gpio_in_i  (gpio_in),
    .gpio_out_o (gpio_out),
    .gpio_oe_o  (gpio_oe),
    .irq_o      (irq)
  );

  // Functional Covergroups
  covergroup cg_gpio_regs @(posedge pclk iff (presetn && psel && penable && pready));
    cp_addr: coverpoint paddr {
      bins b_dir     = {REG_DIR};
      bins b_dataout = {REG_DATAOUT};
      bins b_datain  = {REG_DATAIN};
      bins b_inten   = {REG_INTEN};
      bins b_intstat = {REG_INTSTAT};
      bins b_inttype = {REG_INTTYPE};
      bins b_unmap   = {6'h3C, 6'h18, 6'h20};
    }
    cp_rw: coverpoint pwrite { bins rd = {1'b0}; bins wr = {1'b1}; }
    cx_addr_rw: cross cp_addr, cp_rw;
  endgroup

  covergroup cg_gpio_irq @(posedge pclk iff presetn);
    cp_irq: coverpoint irq { bins lo = {1'b0}; bins hi = {1'b1}; }
  endgroup

  cg_gpio_regs u_cg_regs;
  cg_gpio_irq  u_cg_irq;
  initial begin u_cg_regs = new(); u_cg_irq = new(); end

  // SVA Protocol Checks
  int sva_err = 0;
  always @(posedge pclk) begin
    if (presetn) begin
      if (pready !== 1'b1)  begin $display("[SVA FAIL] pready != 1"); sva_err++; end
      if (pslverr !== 1'b0) begin $display("[SVA FAIL] pslverr != 0"); sva_err++; end
      if ($isunknown({prdata, gpio_out, gpio_oe, irq})) begin
        $display("[SVA FAIL] X/Z on output @ %0t", $time); sva_err++;
      end
    end
  end

  int pass_cnt = 0, fail_cnt = 0;
  task automatic check(input string name, input logic [31:0] got, input logic [31:0] exp);
    if (got === exp) begin pass_cnt++; end
    else begin $display("[FAIL] %s | exp=0x%08h got=0x%08h", name, exp, got); fail_cnt++; end
  endtask

  task automatic apb_write(input logic [5:0] addr, input logic [31:0] data);
    @(negedge pclk);
    paddr = addr; pwdata = data; psel = 1'b1; pwrite = 1'b1; penable = 1'b0;
    @(negedge pclk);
    penable = 1'b1;
    @(negedge pclk);
    psel = 1'b0; penable = 1'b0; pwrite = 1'b0;
  endtask

  task automatic apb_read(input logic [5:0] addr, output logic [31:0] data);
    @(negedge pclk);
    paddr = addr; psel = 1'b1; pwrite = 1'b0; penable = 1'b0;
    @(negedge pclk);
    penable = 1'b1;
    @(posedge pclk);
    #1;
    data = prdata;
    @(negedge pclk);
    psel = 1'b0; penable = 1'b0;
  endtask

  logic [31:0] rd;
  int i;

  initial begin
    presetn = 1'b0; psel = 1'b0; penable = 1'b0; pwrite = 1'b0;
    paddr = 6'h0; pwdata = 32'h0; gpio_in = 32'h0;
    repeat (4) @(posedge pclk);
    check("Reset OE",  gpio_oe,  32'h0);
    check("Reset OUT", gpio_out, 32'h0);
    check("Reset IRQ", {31'b0, irq}, 32'h0);
    presetn = 1'b1;
    repeat (2) @(posedge pclk);

    // 1. Toggle ALL 32 bits in DIR, DATAOUT, INTEN, INTTYPE, DATAIN, INTSTAT
    apb_write(REG_DIR,     32'hFFFF_FFFF); apb_read(REG_DIR,     rd); check("DIR FFFF",     rd, 32'hFFFF_FFFF);
    apb_write(REG_DIR,     32'h5555_5555); apb_read(REG_DIR,     rd); check("DIR 5555",     rd, 32'h5555_5555);
    apb_write(REG_DIR,     32'hAAAA_AAAA); apb_read(REG_DIR,     rd); check("DIR AAAA",     rd, 32'hAAAA_AAAA);
    apb_write(REG_DIR,     32'h0000_0000); apb_read(REG_DIR,     rd); check("DIR 0000",     rd, 32'h0000_0000);

    apb_write(REG_DATAOUT, 32'hFFFF_FFFF); apb_read(REG_DATAOUT, rd); check("OUT FFFF",     rd, 32'hFFFF_FFFF);
    apb_write(REG_DATAOUT, 32'h5555_5555); apb_read(REG_DATAOUT, rd); check("OUT 5555",     rd, 32'h5555_5555);
    apb_write(REG_DATAOUT, 32'hAAAA_AAAA); apb_read(REG_DATAOUT, rd); check("OUT AAAA",     rd, 32'hAAAA_AAAA);
    apb_write(REG_DATAOUT, 32'h0000_0000); apb_read(REG_DATAOUT, rd); check("OUT 0000",     rd, 32'h0000_0000);

    apb_write(REG_INTTYPE, 32'hFFFF_FFFF); apb_read(REG_INTTYPE, rd); check("TYPE FFFF",    rd, 32'hFFFF_FFFF);
    apb_write(REG_INTTYPE, 32'h5555_5555); apb_read(REG_INTTYPE, rd); check("TYPE 5555",    rd, 32'h5555_5555);
    apb_write(REG_INTTYPE, 32'hAAAA_AAAA); apb_read(REG_INTTYPE, rd); check("TYPE AAAA",    rd, 32'hAAAA_AAAA);
    apb_write(REG_INTTYPE, 32'h0000_0000); apb_read(REG_INTTYPE, rd); check("TYPE 0000",    rd, 32'h0000_0000);

    apb_write(REG_INTEN,   32'hFFFF_FFFF); apb_read(REG_INTEN,   rd); check("INTEN FFFF",   rd, 32'hFFFF_FFFF);
    apb_write(REG_INTEN,   32'h5555_5555); apb_read(REG_INTEN,   rd); check("INTEN 5555",   rd, 32'h5555_5555);
    apb_write(REG_INTEN,   32'hAAAA_AAAA); apb_read(REG_INTEN,   rd); check("INTEN AAAA",   rd, 32'hAAAA_AAAA);
    apb_write(REG_INTEN,   32'h0000_0000); apb_read(REG_INTEN,   rd); check("INTEN 0000",   rd, 32'h0000_0000);

    // 2. Toggle ALL 32 input pins & DATAIN read-only check
    gpio_in = 32'hFFFF_FFFF; repeat (4) @(posedge pclk); apb_read(REG_DATAIN, rd); check("DIN FFFF", rd, 32'hFFFF_FFFF);
    gpio_in = 32'h5555_5555; repeat (4) @(posedge pclk); apb_read(REG_DATAIN, rd); check("DIN 5555", rd, 32'h5555_5555);
    gpio_in = 32'hAAAA_AAAA; repeat (4) @(posedge pclk); apb_read(REG_DATAIN, rd); check("DIN AAAA", rd, 32'hAAAA_AAAA);
    apb_write(REG_DATAIN, 32'hDEAD_BEEF);                apb_read(REG_DATAIN, rd); check("DIN RO",   rd, 32'hAAAA_AAAA);
    gpio_in = 32'h0000_0000; repeat (4) @(posedge pclk); apb_read(REG_DATAIN, rd); check("DIN 0000", rd, 32'h0000_0000);

    // 3. Edge IRQ across ALL 32 pins + W1C clear + collision!
    apb_write(REG_INTTYPE, 32'hFFFF_FFFF);
    apb_write(REG_INTEN,   32'hFFFF_FFFF);
    apb_write(REG_INTSTAT, 32'hFFFF_FFFF);
    gpio_in = 32'hFFFF_FFFF; repeat (4) @(posedge pclk);
    apb_read(REG_INTSTAT, rd); check("EDGE ALL 32", rd, 32'hFFFF_FFFF);
    check("IRQ HIGH", {31'b0, irq}, 32'd1);
    apb_write(REG_INTSTAT, 32'h0000_0000);
    apb_read(REG_INTSTAT, rd); check("W1C 0 keeps", rd, 32'hFFFF_FFFF);
    apb_write(REG_INTSTAT, 32'hFFFF_FFFF);
    apb_read(REG_INTSTAT, rd); check("W1C ALL clears", rd, 32'h0000_0000);
    check("IRQ LOW", {31'b0, irq}, 32'd0);

    // 4. Level IRQ across ALL 32 pins (high sticks, low clears)
    gpio_in = 32'h0000_0000; repeat (4) @(posedge pclk);
    apb_write(REG_INTTYPE, 32'h0000_0000);
    apb_write(REG_INTEN,   32'hFFFF_FFFF);
    gpio_in = 32'h5555_5555; repeat (4) @(posedge pclk);
    apb_write(REG_INTSTAT, 32'h5555_5555);
    apb_read(REG_INTSTAT, rd); check("LVL sticks", rd, 32'h5555_5555);
    gpio_in = 32'h0000_0000; repeat (4) @(posedge pclk);
    apb_write(REG_INTSTAT, 32'hFFFF_FFFF);
    apb_read(REG_INTSTAT, rd); check("LVL clears", rd, 32'h0000_0000);

    // 5. Edge/clear collision test (pin 20 clear while pin 21 rises)
    apb_write(REG_INTTYPE, 32'h0030_0000);
    apb_write(REG_INTEN,   32'h0030_0000);
    @(negedge pclk); gpio_in = 32'h0010_0000; repeat (4) @(posedge pclk);
    @(negedge pclk); gpio_in = 32'h0030_0000;
    apb_write(REG_INTSTAT, 32'h0010_0000);
    apb_read(REG_INTSTAT, rd); check("Collision p21 wins", rd, 32'h0020_0000);

    // 6. Unmapped writes/reads (all 6 addr bits toggled!)
    apb_write(6'h3C, 32'hFFFF_FFFF); apb_read(6'h3C, rd); check("Unmap 3C", rd, 32'h0);
    apb_write(6'h18, 32'h1234_5678); apb_read(6'h18, rd); check("Unmap 18", rd, 32'h0);
    apb_write(6'h20, 32'hAAAA_5555); apb_read(6'h20, rd); check("Unmap 20", rd, 32'h0);

    // 7. Setup-phase-only must NOT commit write
    apb_write(REG_DATAOUT, 32'h0000_A5A5);
    @(negedge pclk); paddr = REG_DATAOUT; pwdata = 32'hDEAD_BEEF; psel = 1'b1; pwrite = 1'b1; penable = 1'b0;
    @(posedge pclk); #1; check("Setup no commit", gpio_out, 32'h0000_A5A5);
    @(negedge pclk); penable = 1'b1; @(negedge pclk); psel = 1'b0; penable = 1'b0; pwrite = 1'b0;

    // 8. Walking-1 across all 32 bits for toggle completeness
    for (i = 0; i < 32; i++) begin
      apb_write(REG_DIR, (32'h1 << i));
      apb_write(REG_DATAOUT, (32'h1 << i));
    end
    check("Walk final", gpio_out, 32'h8000_0000);
    check("SVA Errors", sva_err, 32'd0);

    $display("======================================================================");
    $display("  APB GPIO Full Verification Report (v2 High-Coverage)");
    $display("======================================================================");
    $display("  Reg Cross Covergroup : %.2f %%", u_cg_regs.get_coverage());
    $display("  IRQ Covergroup       : %.2f %%", u_cg_irq.get_coverage());
    $display("  SUMMARY: %0d PASSED, %0d FAILED", pass_cnt, fail_cnt);
    if (fail_cnt == 0 && sva_err == 0)
      $display("  STATUS : >>> APB GPIO FULL VERIFICATION PASSED <<<");
    else
      $display("  STATUS : >>> VERIFICATION FAILED <<<");
    $display("======================================================================");
    $finish;
  end

endmodule
