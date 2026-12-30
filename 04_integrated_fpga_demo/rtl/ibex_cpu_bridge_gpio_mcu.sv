// ==============================================================================
// UniCoverge Technology - Self-Contained MCU Wrapper
// Contains: #1 Ibex RV32IMC + OBI->AHB + AHB Bus + #3 AHB->APB Bridge + #4 GPIO
// ==============================================================================

`timescale 1ns/1ps

module ibex_cpu_bridge_gpio_mcu #(
  parameter int SRAM0_DEPTH = 1024, // 4 KB Boot/Code SRAM @ 0x0000_0000
  parameter int SRAM1_DEPTH = 256,  // 1 KB Data SRAM @ 0x2000_0000
  parameter     INIT_FILE   = "boot_firmware.mem"
) (
  input  logic        clk_i,
  input  logic        rst_ni,
  input  logic        fetch_enable_i,
  input  logic [31:0] gpio_in_i,
  output logic [31:0] gpio_out_o,
  output logic [31:0] gpio_oe_o,
  output logic        gpio_irq_o
);

  // CPU <-> OBI-to-AHB
  logic        instr_req, instr_gnt, instr_rvalid, instr_err;
  logic [31:0] instr_addr, instr_rdata;
  logic        data_req, data_gnt, data_rvalid, data_we, data_err;
  logic [3:0]  data_be;
  logic [31:0] data_addr, data_wdata, data_rdata;

  // AHB Master 0
  logic        m0_hbusreq, m0_hlock, m0_hgrant;
  logic [31:0] m0_haddr, m0_hwdata;
  logic [1:0]  m0_htrans;
  logic        m0_hwrite;
  logic [2:0]  m0_hsize, m0_hburst;

  // Shared AHB Response
  logic [31:0] ahb_hrdata;
  logic        ahb_hready, ahb_hresp;

  // AHB Slave 2 <-> AHB-to-APB Bridge
  logic        s2_hsel, s2_hwrite, s2_hready, s2_hreadyout;
  logic [1:0]  s2_htrans, s2_hresp_2b;
  logic [2:0]  s2_hsize;
  logic [31:0] s2_haddr, s2_hwdata, s2_hrdata;

  // APB Bus
  logic [31:0] apb_paddr, apb_pwdata, apb_prdata;
  logic        apb_psel, apb_penable, apb_pwrite, apb_pready, apb_pslverr;
  logic        psel_mem, psel_gpio, psel_uart, psel_timer;
  logic        psel_i2c, psel_spi, psel_irq, psel_default;
  logic [31:0] prdata_mem, prdata_gpio;
  logic        pready_mem, pslverr_mem, pready_gpio, pslverr_gpio;

  // Pre-loadable Boot SRAM (0x0000_0000) & Data SRAM (0x2000_0000)
  // Instantiate AHB infrastructure directly so SRAM0 loads INIT_FILE cleanly
  wire [3:0]  hmaster;
  wire        hmastlock;
  wire [31:0] haddr, hwdata_addr_mux;
  wire [1:0]  htrans;
  wire        hwrite;
  wire [2:0]  hsize, hburst;
  reg  [3:0]  hmaster_data_q;
  wire [31:0] hwdata;
  wire        hsel_0, hreadyout_0, hresp_0;
  wire [31:0] hrdata_0;
  wire        hsel_1, hreadyout_1, hresp_1;
  wire [31:0] hrdata_1;

  always_ff @(posedge clk_i or negedge rst_ni) begin
    if (!rst_ni)          hmaster_data_q <= 4'd0;
    else if (ahb_hready)  hmaster_data_q <= hmaster;
  end
  assign hwdata = (hmaster_data_q == 4'd0) ? m0_hwdata : 32'b0;

  assign s2_haddr  = haddr;
  assign s2_htrans = htrans;
  assign s2_hwrite = hwrite;
  assign s2_hsize  = hsize;
  assign s2_hwdata = hwdata;
  assign s2_hready = ahb_hready;

  // 1. Ibex RV32IMC Core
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
    .SecureIbex      (1'b0)
  ) u_ibex (
    .clk_i                    (clk_i),
    .rst_ni                   (rst_ni),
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
    .irq_software_i           (1'b0),
    .irq_timer_i              (1'b0),
    .irq_external_i           (gpio_irq_o),
    .irq_fast_i               (15'b0),
    .irq_nm_i                 (1'b0),
    .scramble_key_valid_i     (1'b0),
    .scramble_key_i           ('0),
    .scramble_nonce_i         ('0),
    .scramble_req_o           (),
    .debug_req_i              (1'b0),
    .crash_dump_o             (),
    .double_fault_seen_o      (),
    .fetch_enable_i           (fetch_enable_i ? ibex_pkg::IbexMuBiOn : ibex_pkg::IbexMuBiOff),
    .mcounteren_writable_i    (ibex_pkg::IbexMuBiOn),
    .alert_minor_o            (),
    .alert_major_internal_o   (),
    .alert_major_bus_o        (),
    .core_sleep_o             (),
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

  // 2. OBI -> AHB Adapter
  ibex_obi_to_ahb u_obi_to_ahb (
    .clk_i(clk_i), .rst_ni(rst_ni),
    .instr_req_i(instr_req), .instr_gnt_o(instr_gnt), .instr_rvalid_o(instr_rvalid),
    .instr_addr_i(instr_addr), .instr_rdata_o(instr_rdata), .instr_err_o(instr_err),
    .data_req_i(data_req), .data_gnt_o(data_gnt), .data_rvalid_o(data_rvalid),
    .data_we_i(data_we), .data_be_i(data_be), .data_addr_i(data_addr),
    .data_wdata_i(data_wdata), .data_rdata_o(data_rdata), .data_err_o(data_err),
    .hbusreq_o(m0_hbusreq), .hlock_o(m0_hlock), .hgrant_i(m0_hgrant),
    .haddr_o(m0_haddr), .htrans_o(m0_htrans), .hwrite_o(m0_hwrite),
    .hsize_o(m0_hsize), .hburst_o(m0_hburst), .hwdata_o(m0_hwdata),
    .hrdata_i(ahb_hrdata), .hready_i(ahb_hready), .hresp_i(ahb_hresp)
  );

  // 3. AHB Bus (Arbiter + M2S Mux + Interconnect + SRAM0/1)
  ahb_arbiter u_arbiter (
    .HCLK(clk_i), .HRESETn(rst_ni), .HREADY(ahb_hready),
    .HBUSREQ_0(m0_hbusreq), .HLOCK_0(m0_hlock),
    .HBUSREQ_1(1'b0), .HLOCK_1(1'b0),
    .HTRANS(htrans), .HBURST(hburst),
    .HGRANT_0(m0_hgrant), .HGRANT_1(),
    .HMASTER(hmaster), .HMASTLOCK(hmastlock)
  );

  ahb_m2s_mux #(32, 32) u_m2s_mux (
    .HMASTER(hmaster),
    .HADDR_0(m0_haddr), .HTRANS_0(m0_htrans), .HWRITE_0(m0_hwrite),
    .HSIZE_0(m0_hsize), .HBURST_0(m0_hburst), .HWDATA_0(m0_hwdata),
    .HADDR_1(32'b0), .HTRANS_1(2'b00), .HWRITE_1(1'b0),
    .HSIZE_1(3'b010), .HBURST_1(3'b000), .HWDATA_1(32'b0),
    .HADDR(haddr), .HTRANS(htrans), .HWRITE(hwrite),
    .HSIZE(hsize), .HBURST(hburst), .HWDATA(hwdata_addr_mux)
  );

  ahb_interconnect #(32, 32) u_interconnect (
    .HCLK(clk_i), .HRESETn(rst_ni),
    .HADDR(haddr), .HTRANS(htrans), .HWRITE(hwrite),
    .HSIZE(hsize), .HBURST(hburst), .HWDATA(hwdata),
    .HRDATA(ahb_hrdata), .HREADY(ahb_hready), .HRESP(ahb_hresp),
    .HSEL_0(hsel_0), .HRDATA_0(hrdata_0), .HREADYOUT_0(hreadyout_0), .HRESP_0(hresp_0),
    .HSEL_1(hsel_1), .HRDATA_1(hrdata_1), .HREADYOUT_1(hreadyout_1), .HRESP_1(hresp_1),
    .HSEL_2(s2_hsel), .HRDATA_2(s2_hrdata), .HREADYOUT_2(s2_hreadyout), .HRESP_2(s2_hresp_2b[0])
  );

  ahb_sram_slave #(.MEM_DEPTH(SRAM0_DEPTH), .INIT_FILE(INIT_FILE)) u_sram_0 (
    .HCLK(clk_i), .HRESETn(rst_ni), .HSEL(hsel_0), .HADDR(haddr),
    .HTRANS(htrans), .HWRITE(hwrite), .HSIZE(hsize), .HREADY(ahb_hready),
    .HWDATA(hwdata), .HREADYOUT(hreadyout_0), .HRESP(hresp_0), .HRDATA(hrdata_0)
  );

  ahb_sram_slave #(.MEM_DEPTH(SRAM1_DEPTH)) u_sram_1 (
    .HCLK(clk_i), .HRESETn(rst_ni), .HSEL(hsel_1), .HADDR(haddr),
    .HTRANS(htrans), .HWRITE(hwrite), .HSIZE(hsize), .HREADY(ahb_hready),
    .HWDATA(hwdata), .HREADYOUT(hreadyout_1), .HRESP(hresp_1), .HRDATA(hrdata_1)
  );

  // 4. AHB-to-APB Bridge
  ahb_to_apb_bridge #(32, 32) u_ahb_to_apb (
    .HCLK(clk_i), .HRESETn(rst_ni),
    .HSEL(s2_hsel), .HADDR(s2_haddr), .HTRANS(s2_htrans),
    .HWRITE(s2_hwrite), .HSIZE(s2_hsize), .HWDATA(s2_hwdata),
    .HREADY(s2_hready), .HRDATA(s2_hrdata), .HREADYOUT(s2_hreadyout), .HRESP(s2_hresp_2b),
    .PADDR(apb_paddr), .PSEL(apb_psel), .PENABLE(apb_penable),
    .PWRITE(apb_pwrite), .PWDATA(apb_pwdata), .PRDATA(apb_prdata),
    .PREADY(apb_pready), .PSLVERR(apb_pslverr)
  );

  // 5. APB Decoder
  apb_interconnect_decoder u_apb_decoder (
    .PADDR(apb_paddr), .PSEL_in(apb_psel),
    .PSEL_MEM(psel_mem), .PSEL_GPIO(psel_gpio), .PSEL_UART(psel_uart),
    .PSEL_TIMER(psel_timer), .PSEL_I2C(psel_i2c), .PSEL_SPI(psel_spi),
    .PSEL_IRQ(psel_irq), .PSEL_DEFAULT(psel_default),
    .PRDATA_MEM(prdata_mem), .PREADY_MEM(pready_mem), .PSLVERR_MEM(pslverr_mem),
    .PRDATA_GPIO(prdata_gpio), .PREADY_GPIO(pready_gpio), .PSLVERR_GPIO(pslverr_gpio),
    .PRDATA_UART(32'hDEAD_BEEF), .PREADY_UART(1'b1), .PSLVERR_UART(1'b1),
    .PRDATA_TIMER(32'hDEAD_BEEF), .PREADY_TIMER(1'b1), .PSLVERR_TIMER(1'b1),
    .PRDATA_I2C(32'hDEAD_BEEF), .PREADY_I2C(1'b1), .PSLVERR_I2C(1'b1),
    .PRDATA_SPI(32'hDEAD_BEEF), .PREADY_SPI(1'b1), .PSLVERR_SPI(1'b1),
    .PRDATA_IRQ(32'hDEAD_BEEF), .PREADY_IRQ(1'b1), .PSLVERR_IRQ(1'b1),
    .PRDATA_out(apb_prdata), .PREADY_out(apb_pready), .PSLVERR_out(apb_pslverr)
  );

  apb_scratch_ram #(64) u_apb_scratch (
    .PCLK(clk_i), .PRESETn(rst_ni), .PSEL(psel_mem), .PENABLE(apb_penable),
    .PWRITE(apb_pwrite), .PADDR(apb_paddr), .PWDATA(apb_pwdata),
    .PRDATA(prdata_mem), .PREADY(pready_mem), .PSLVERR(pslverr_mem)
  );

  // 6. APB GPIO (Slot 1 @ 0x4000_1000)
  apb_gpio #(.ADDR_WIDTH(6), .DATA_WIDTH(32), .NUM_GPIOS(32)) u_apb_gpio (
    .pclk_i(clk_i), .presetn_i(rst_ni),
    .paddr_i(apb_paddr[5:0]), .psel_i(psel_gpio), .penable_i(apb_penable),
    .pwrite_i(apb_pwrite), .pwdata_i(apb_pwdata),
    .prdata_o(prdata_gpio), .pready_o(pready_gpio), .pslverr_o(pslverr_gpio),
    .gpio_in_i(gpio_in_i), .gpio_out_o(gpio_out_o), .gpio_oe_o(gpio_oe_o),
    .irq_o(gpio_irq_o)
  );

endmodule
