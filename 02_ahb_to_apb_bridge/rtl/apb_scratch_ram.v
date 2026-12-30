`timescale 1ns / 1ps
// ==============================================================================
// UniCoverge Technology - AMBA APB3 Scratch Memory / Test Slave (Slot 0)
// Address: 0x4000_0000 - 0x4000_03FF (256 x 32-bit words)
// Supports zero wait-state (even word) and 1 wait-state (PADDR[2]==1) access
// to validate AHB-to-APB bridge wait-state handshaking.
// ==============================================================================

module apb_scratch_ram #(
    parameter DEPTH = 256
)(
    input  wire        PCLK,
    input  wire        PRESETn,
    input  wire        PSEL,
    input  wire        PENABLE,
    input  wire        PWRITE,
    input  wire [31:0] PADDR,
    input  wire [31:0] PWDATA,
    output wire [31:0] PRDATA,
    output wire        PREADY,
    output wire        PSLVERR
);

    localparam integer IDX_BITS = $clog2(DEPTH);

    reg [31:0] mem [0:DEPTH-1];
    reg        wait_done_q;

    wire [IDX_BITS-1:0] idx = PADDR[IDX_BITS+1:2];
    wire needs_wait = PADDR[2]; // Inject 1 wait state on odd word addresses

    always @(posedge PCLK or negedge PRESETn) begin
        if (!PRESETn) begin
            wait_done_q <= 1'b0;
        end else if (PSEL && PENABLE) begin
            if (needs_wait && !wait_done_q) begin
                wait_done_q <= 1'b1;
            end else begin
                wait_done_q <= 1'b0;
                if (PWRITE) begin
                    mem[idx] <= PWDATA;
                end
            end
        end else begin
            wait_done_q <= 1'b0;
        end
    end

    assign PREADY  = (PSEL && PENABLE && needs_wait) ? wait_done_q : 1'b1;
    assign PRDATA  = (PSEL && !PWRITE) ? mem[idx] : 32'h0000_0000;
    assign PSLVERR = 1'b0;

endmodule
