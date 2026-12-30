`timescale 1ns/1ps
// ==============================================================================
// Multi-Master AMBA AHB (v2.0) System Top
// Source: https://github.com/Udaykumarkkk/AHB
// Phase 4 Updates:
//   - Slave 0 (0x0000_0000) : SRAM 0
//   - Slave 1 (0x2000_0000) : SRAM 1
//   - Slave 2 (0x4000_0000) : Exported port for AHB-to-APB Bridge
//   - Registered hmaster_data_q for proper data-phase HWDATA muxing.
// ==============================================================================

module ahb_system_top #(
    parameter ADDR_WIDTH  = 32,
    parameter DATA_WIDTH  = 32,
    parameter SRAM0_DEPTH = 256,
    parameter SRAM1_DEPTH = 256
)(
    input  wire                  HCLK,
    input  wire                  HRESETn,

    // Master 0 Interface (Ibex CPU)
    input  wire                  HBUSREQ_0,
    input  wire                  HLOCK_0,
    output wire                  HGRANT_0,
    input  wire [ADDR_WIDTH-1:0] HADDR_0,
    input  wire [1:0]            HTRANS_0,
    input  wire                  HWRITE_0,
    input  wire [2:0]            HSIZE_0,
    input  wire [2:0]            HBURST_0,
    input  wire [DATA_WIDTH-1:0] HWDATA_0,

    // Master 1 Interface (DMA / External Master)
    input  wire                  HBUSREQ_1,
    input  wire                  HLOCK_1,
    output wire                  HGRANT_1,
    input  wire [ADDR_WIDTH-1:0] HADDR_1,
    input  wire [1:0]            HTRANS_1,
    input  wire                  HWRITE_1,
    input  wire [2:0]            HSIZE_1,
    input  wire [2:0]            HBURST_1,
    input  wire [DATA_WIDTH-1:0] HWDATA_1,

    // Common System Responses to Masters
    output wire [DATA_WIDTH-1:0] HRDATA,
    output wire                  HREADY,
    output wire                  HRESP,

    // Exported Slave 2 Interface (0x4000_0000 : AHB-to-APB Bridge)
    output wire                  S2_HSEL,
    output wire [ADDR_WIDTH-1:0] S2_HADDR,
    output wire [1:0]            S2_HTRANS,
    output wire                  S2_HWRITE,
    output wire [2:0]            S2_HSIZE,
    output wire [DATA_WIDTH-1:0] S2_HWDATA,
    output wire                  S2_HREADY,
    input  wire [DATA_WIDTH-1:0] S2_HRDATA,
    input  wire                  S2_HREADYOUT,
    input  wire                  S2_HRESP
);

    wire [3:0]            HMASTER;
    wire                  HMASTLOCK;
    wire [ADDR_WIDTH-1:0] HADDR;
    wire [1:0]            HTRANS;
    wire                  HWRITE;
    wire [2:0]            HSIZE;
    wire [2:0]            HBURST;
    wire [DATA_WIDTH-1:0] HWDATA_addr_mux;
    reg  [3:0]            hmaster_data_q;
    wire [DATA_WIDTH-1:0] HWDATA;

    wire                  HSEL_0, HREADYOUT_0, HRESP_0;
    wire [DATA_WIDTH-1:0] HRDATA_0;
    wire                  HSEL_1, HREADYOUT_1, HRESP_1;
    wire [DATA_WIDTH-1:0] HRDATA_1;
    wire                  HSEL_2;

    always @(posedge HCLK or negedge HRESETn) begin
        if (!HRESETn) begin
            hmaster_data_q <= 4'd0;
        end else if (HREADY) begin
            hmaster_data_q <= HMASTER;
        end
    end

    assign HWDATA = (hmaster_data_q == 4'd0) ? HWDATA_0 :
                    (hmaster_data_q == 4'd1) ? HWDATA_1 : {DATA_WIDTH{1'b0}};

    // Export Slave 2 bus signals to AHB-to-APB Bridge
    assign S2_HSEL   = HSEL_2;
    assign S2_HADDR  = HADDR;
    assign S2_HTRANS = HTRANS;
    assign S2_HWRITE = HWRITE;
    assign S2_HSIZE  = HSIZE;
    assign S2_HWDATA = HWDATA;
    assign S2_HREADY = HREADY;

    // 1. Central Arbiter
    ahb_arbiter u_arbiter (
        .HCLK(HCLK),
        .HRESETn(HRESETn),
        .HREADY(HREADY),
        .HBUSREQ_0(HBUSREQ_0),
        .HLOCK_0(HLOCK_0),
        .HBUSREQ_1(HBUSREQ_1),
        .HLOCK_1(HLOCK_1),
        .HTRANS(HTRANS),
        .HBURST(HBURST),
        .HGRANT_0(HGRANT_0),
        .HGRANT_1(HGRANT_1),
        .HMASTER(HMASTER),
        .HMASTLOCK(HMASTLOCK)
    );

    // 2. Master-to-Slave MUX (Address & Control Phase)
    ahb_m2s_mux #(ADDR_WIDTH, DATA_WIDTH) u_m2s_mux (
        .HMASTER(HMASTER),
        .HADDR_0(HADDR_0), .HTRANS_0(HTRANS_0), .HWRITE_0(HWRITE_0),
        .HSIZE_0(HSIZE_0), .HBURST_0(HBURST_0), .HWDATA_0(HWDATA_0),
        .HADDR_1(HADDR_1), .HTRANS_1(HTRANS_1), .HWRITE_1(HWRITE_1),
        .HSIZE_1(HSIZE_1), .HBURST_1(HBURST_1), .HWDATA_1(HWDATA_1),
        .HADDR(HADDR), .HTRANS(HTRANS), .HWRITE(HWRITE),
        .HSIZE(HSIZE), .HBURST(HBURST), .HWDATA(HWDATA_addr_mux)
    );

    // 3. Address Decoder & Return Multiplexer
    ahb_interconnect #(ADDR_WIDTH, DATA_WIDTH) u_interconnect (
        .HCLK(HCLK),
        .HRESETn(HRESETn),
        .HADDR(HADDR),
        .HTRANS(HTRANS),
        .HWRITE(HWRITE),
        .HSIZE(HSIZE),
        .HBURST(HBURST),
        .HWDATA(HWDATA),
        .HRDATA(HRDATA),
        .HREADY(HREADY),
        .HRESP(HRESP),
        .HSEL_0(HSEL_0),
        .HRDATA_0(HRDATA_0),
        .HREADYOUT_0(HREADYOUT_0),
        .HRESP_0(HRESP_0),
        .HSEL_1(HSEL_1),
        .HRDATA_1(HRDATA_1),
        .HREADYOUT_1(HREADYOUT_1),
        .HRESP_1(HRESP_1),
        .HSEL_2(HSEL_2),
        .HRDATA_2(S2_HRDATA),
        .HREADYOUT_2(S2_HREADYOUT),
        .HRESP_2(S2_HRESP)
    );

    // 4. Slaves (SRAM 0 @ 0x0000_0000, SRAM 1 @ 0x2000_0000)
    ahb_sram_slave #(SRAM0_DEPTH, ADDR_WIDTH, DATA_WIDTH) u_sram_0 (
        .HCLK(HCLK), .HRESETn(HRESETn), .HSEL(HSEL_0), .HADDR(HADDR),
        .HTRANS(HTRANS), .HWRITE(HWRITE), .HSIZE(HSIZE), .HREADY(HREADY),
        .HWDATA(HWDATA), .HREADYOUT(HREADYOUT_0), .HRESP(HRESP_0), .HRDATA(HRDATA_0)
    );

    ahb_sram_slave #(SRAM1_DEPTH, ADDR_WIDTH, DATA_WIDTH) u_sram_1 (
        .HCLK(HCLK), .HRESETn(HRESETn), .HSEL(HSEL_1), .HADDR(HADDR),
        .HTRANS(HTRANS), .HWRITE(HWRITE), .HSIZE(HSIZE), .HREADY(HREADY),
        .HWDATA(HWDATA), .HREADYOUT(HREADYOUT_1), .HRESP(HRESP_1), .HRDATA(HRDATA_1)
    );

endmodule
