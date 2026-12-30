`timescale 1ns/1ps
// ==============================================================================
// AMBA AHB Interconnect (Address Decoder, Default Error Slave & Read Mux)
// Source: https://github.com/Udaykumarkkk/AHB
// Phase 4 Memory Map:
//   Slave 0 (0x0000_0000 - 0x0000_FFFF) : SRAM 0 (Boot / Code)
//   Slave 1 (0x2000_0000 - 0x2000_FFFF) : SRAM 1 (Data)
//   Slave 2 (0x4000_0000 - 0x4000_FFFF) : AHB-to-APB Bridge (Peripherals)
//   Other   (e.g. 0x6000_0000+)         : Default 2-cycle ERROR Slave
// ==============================================================================

module ahb_interconnect #(
    parameter ADDR_WIDTH = 32,
    parameter DATA_WIDTH = 32
)(
    input  wire                  HCLK,
    input  wire                  HRESETn,

    // Master Interface (Muxed from M2S)
    input  wire [ADDR_WIDTH-1:0] HADDR,
    input  wire [1:0]            HTRANS,
    input  wire                  HWRITE,
    input  wire [2:0]            HSIZE,
    input  wire [2:0]            HBURST,
    input  wire [DATA_WIDTH-1:0] HWDATA,
    output wire [DATA_WIDTH-1:0] HRDATA,
    output wire                  HREADY,
    output wire                  HRESP,

    // Slave 0 Interface (0x0000_0000 - 0x0000_FFFF : SRAM 0 / Boot)
    output wire                  HSEL_0,
    input  wire [DATA_WIDTH-1:0] HRDATA_0,
    input  wire                  HREADYOUT_0,
    input  wire                  HRESP_0,

    // Slave 1 Interface (0x2000_0000 - 0x2000_FFFF : SRAM 1 / Data)
    output wire                  HSEL_1,
    input  wire [DATA_WIDTH-1:0] HRDATA_1,
    input  wire                  HREADYOUT_1,
    input  wire                  HRESP_1,

    // Slave 2 Interface (0x4000_0000 - 0x4000_FFFF : AHB-to-APB Bridge)
    output wire                  HSEL_2,
    input  wire [DATA_WIDTH-1:0] HRDATA_2,
    input  wire                  HREADYOUT_2,
    input  wire                  HRESP_2
);

    // Decode logic (Address Phase)
    wire sel_s0 = (HADDR[31:16] == 16'h0000);
    wire sel_s1 = (HADDR[31:16] == 16'h2000);
    wire sel_s2 = (HADDR[31:16] == 16'h4000);

    assign HSEL_0 = sel_s0;
    assign HSEL_1 = sel_s1;
    assign HSEL_2 = sel_s2;

    // Track active slave and active transaction into Data Phase
    reg [1:0] slave_sel_q;
    reg       trans_active_q;
    always @(posedge HCLK or negedge HRESETn) begin
        if (!HRESETn) begin
            slave_sel_q    <= 2'b00;
            trans_active_q <= 1'b0;
        end else if (HREADY) begin
            trans_active_q <= (HTRANS == 2'b10 || HTRANS == 2'b11);
            if (sel_s0)      slave_sel_q <= 2'b00;
            else if (sel_s1) slave_sel_q <= 2'b01;
            else if (sel_s2) slave_sel_q <= 2'b10;
            else             slave_sel_q <= 2'b11; // Default Error Slave
        end
    end

    // Default Slave: AMBA AHB 2-cycle ERROR response
    reg err_state_q;
    wire def_err_hit = (slave_sel_q == 2'b11) && trans_active_q;

    always @(posedge HCLK or negedge HRESETn) begin
        if (!HRESETn) begin
            err_state_q <= 1'b0;
        end else if (def_err_hit && !err_state_q) begin
            err_state_q <= 1'b1;
        end else begin
            err_state_q <= 1'b0;
        end
    end

    wire default_ready = def_err_hit ? err_state_q : 1'b1;
    wire default_resp  = def_err_hit ? 1'b1        : 1'b0;

    // Read Data & Response Mux
    assign HRDATA = (slave_sel_q == 2'b00) ? HRDATA_0 :
                    (slave_sel_q == 2'b01) ? HRDATA_1 :
                    (slave_sel_q == 2'b10) ? HRDATA_2 : {DATA_WIDTH{1'b0}};

    assign HREADY = (slave_sel_q == 2'b00) ? HREADYOUT_0 :
                    (slave_sel_q == 2'b01) ? HREADYOUT_1 :
                    (slave_sel_q == 2'b10) ? HREADYOUT_2 : default_ready;

    assign HRESP  = (slave_sel_q == 2'b00) ? HRESP_0 :
                    (slave_sel_q == 2'b01) ? HRESP_1 :
                    (slave_sel_q == 2'b10) ? HRESP_2 : default_resp;

endmodule
