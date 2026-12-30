`timescale 1ns / 1ps
// ==============================================================================
// UniCoverge Technology - AMBA AHB to APB Bridge
// Source: Uploaded AHB_TO_APB.zip (ahb_to_apb_bridge.v)
// Phase 4 Integration Fixes:
//   - Fixed ST_IDLE/ST_ACCESS -> ST_SETUP address/write latching bug where
//     previous addr_reg/write_reg was driven instead of the current AHB transfer.
//   - Fixed HWDATA data-phase alignment: in ST_SETUP, PWDATA forwards live
//     HWDATA (valid during AHB data phase), then latches into wdata_reg on
//     entry to ST_ACCESS so PWDATA stays stable across APB wait states.
//   - Kept exact original port list for drop-in compatibility.
// ==============================================================================

module ahb_to_apb_bridge #(
    parameter ADDR_WIDTH = 32,
    parameter DATA_WIDTH = 32
)(
    // AHB Global Signals
    input  wire                    HCLK,
    input  wire                    HRESETn,

    // AHB Slave Interface
    input  wire                    HSEL,
    input  wire [ADDR_WIDTH-1:0]   HADDR,
    input  wire [1:0]              HTRANS,     // 2'b00: IDLE, 2'b10: NONSEQ, 2'b11: SEQ
    input  wire                    HWRITE,
    input  wire [2:0]              HSIZE,
    input  wire [DATA_WIDTH-1:0]   HWDATA,
    input  wire                    HREADY,
    output wire [DATA_WIDTH-1:0]   HRDATA,
    output wire                    HREADYOUT,
    output wire [1:0]              HRESP,      // 2'b00: OKAY, 2'b01: ERROR

    // APB Master Interface
    output wire [ADDR_WIDTH-1:0]   PADDR,
    output wire                    PSEL,
    output wire                    PENABLE,
    output wire                    PWRITE,
    output wire [DATA_WIDTH-1:0]   PWDATA,
    input  wire [DATA_WIDTH-1:0]   PRDATA,
    input  wire                    PREADY,
    input  wire                    PSLVERR
);

    localparam [1:0] ST_IDLE   = 2'b00;
    localparam [1:0] ST_SETUP  = 2'b01;
    localparam [1:0] ST_ACCESS = 2'b10;

    reg [1:0]            state;
    reg [ADDR_WIDTH-1:0] addr_reg;
    reg                  write_reg;
    reg [DATA_WIDTH-1:0] wdata_reg;

    wire ahb_transfer_req = HSEL && HREADY && (HTRANS == 2'b10 || HTRANS == 2'b11);

    always @(posedge HCLK or negedge HRESETn) begin
        if (!HRESETn) begin
            state     <= ST_IDLE;
            addr_reg  <= {ADDR_WIDTH{1'b0}};
            write_reg <= 1'b0;
            wdata_reg <= {DATA_WIDTH{1'b0}};
        end else begin
            case (state)
                ST_IDLE: begin
                    if (ahb_transfer_req) begin
                        addr_reg  <= HADDR;
                        write_reg <= HWRITE;
                        state     <= ST_SETUP;
                    end
                end

                ST_SETUP: begin
                    // HWDATA is valid during the AHB data phase (this cycle)
                    wdata_reg <= HWDATA;
                    state     <= ST_ACCESS;
                end

                ST_ACCESS: begin
                    if (PREADY) begin
                        if (ahb_transfer_req) begin
                            addr_reg  <= HADDR;
                            write_reg <= HWRITE;
                            state     <= ST_SETUP;
                        end else begin
                            state     <= ST_IDLE;
                        end
                    end
                end

                default: state <= ST_IDLE;
            endcase
        end
    end

    // APB Outputs (registered control; HWDATA captured cleanly at SETUP->ACCESS)
    assign PSEL    = (state == ST_SETUP) || (state == ST_ACCESS);
    assign PENABLE = (state == ST_ACCESS);
    assign PADDR   = addr_reg;
    assign PWRITE  = write_reg;
    assign PWDATA  = (state == ST_SETUP) ? HWDATA : wdata_reg;

    // AHB Response Routing
    assign HRDATA    = (state == ST_ACCESS && !write_reg) ? PRDATA : {DATA_WIDTH{1'b0}};
    assign HRESP     = (state == ST_ACCESS && PREADY && PSLVERR) ? 2'b01 : 2'b00;
    assign HREADYOUT = (state == ST_IDLE) ? 1'b1 : (state == ST_ACCESS && PREADY);

endmodule
