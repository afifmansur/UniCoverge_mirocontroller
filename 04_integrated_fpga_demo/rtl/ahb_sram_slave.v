`timescale 1ns/1ps
// ==============================================================================
// AMBA AHB Synchronous SRAM Slave (with optional FPGA BRAM INIT_FILE)
// ==============================================================================
module ahb_sram_slave #(
    parameter MEM_DEPTH  = 256,
    parameter ADDR_WIDTH = 32,
    parameter DATA_WIDTH = 32,
    parameter INIT_FILE  = ""
)(
    input  wire                  HCLK,
    input  wire                  HRESETn,
    input  wire                  HSEL,
    input  wire [ADDR_WIDTH-1:0] HADDR,
    input  wire [1:0]            HTRANS,
    input  wire                  HWRITE,
    input  wire [2:0]            HSIZE,
    input  wire                  HREADY,
    input  wire [DATA_WIDTH-1:0] HWDATA,
    output wire                  HREADYOUT,
    output wire                  HRESP,
    output wire [DATA_WIDTH-1:0] HRDATA
);
    localparam integer IDX_BITS = $clog2(MEM_DEPTH);
    reg [DATA_WIDTH-1:0] mem [0:MEM_DEPTH-1];

    integer ii;
    initial begin
        for (ii = 0; ii < MEM_DEPTH; ii = ii + 1) mem[ii] = 32'h0000_0013; // NOP
        if (INIT_FILE != "") $readmemh(INIT_FILE, mem);
    end

    reg [ADDR_WIDTH-1:0] addr_q;
    reg                  write_q;
    reg [2:0]            size_q;
    reg                  active_q;

    wire valid_transfer = HSEL && HREADY && (HTRANS == 2'b10 || HTRANS == 2'b11);
    wire [IDX_BITS-1:0] word_idx = addr_q[IDX_BITS+1:2];

    always @(posedge HCLK or negedge HRESETn) begin
        if (!HRESETn) begin
            addr_q   <= {ADDR_WIDTH{1'b0}};
            write_q  <= 1'b0;
            size_q   <= 3'b010;
            active_q <= 1'b0;
        end else if (HREADY) begin
            addr_q   <= HADDR;
            write_q  <= HWRITE;
            size_q   <= HSIZE;
            active_q <= valid_transfer;
        end
    end

    reg [3:0] byte_en;
    always @(*) begin
        case (size_q)
            3'b000: begin
                case (addr_q[1:0])
                    2'b00: byte_en = 4'b0001;
                    2'b01: byte_en = 4'b0010;
                    2'b10: byte_en = 4'b0100;
                    2'b11: byte_en = 4'b1000;
                endcase
            end
            3'b001:  byte_en = addr_q[1] ? 4'b1100 : 4'b0011;
            default: byte_en = 4'b1111;
        endcase
    end

    always @(posedge HCLK) begin
        if (HREADY && active_q && write_q) begin
            if (byte_en[0]) mem[word_idx][7:0]   <= HWDATA[7:0];
            if (byte_en[1]) mem[word_idx][15:8]  <= HWDATA[15:8];
            if (byte_en[2]) mem[word_idx][23:16] <= HWDATA[23:16];
            if (byte_en[3]) mem[word_idx][31:24] <= HWDATA[31:24];
        end
    end

    assign HRDATA    = (active_q && !write_q) ? mem[word_idx] : {DATA_WIDTH{1'b0}};
    assign HREADYOUT = 1'b1;
    assign HRESP     = 1'b0;
endmodule
