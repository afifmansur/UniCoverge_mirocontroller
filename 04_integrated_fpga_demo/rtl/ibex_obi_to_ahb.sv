// ==============================================================================
// UniCoverge Technology - Ibex OBI (Instr + Data) to AMBA AHB Master Adapter
// Module: ibex_obi_to_ahb
// File: ibex_obi_to_ahb.sv
//
// Description:
//   Arbitrates Ibex RV32IMC instruction and data OBI memory requests onto a
//   single AMBA AHB (v2.0) master port (connected to Master 0 of
//   ahb_system_top). Data accesses have priority over instruction fetches to
//   prevent load/store starvation. Supports byte, halfword, and word transfers
//   plus 2-cycle AHB ERROR responses.
// ==============================================================================

`timescale 1ns/1ps

module ibex_obi_to_ahb (
  input  logic        clk_i,
  input  logic        rst_ni,

  // Ibex Instruction OBI Interface
  input  logic        instr_req_i,
  output logic        instr_gnt_o,
  output logic        instr_rvalid_o,
  input  logic [31:0] instr_addr_i,
  output logic [31:0] instr_rdata_o,
  output logic        instr_err_o,

  // Ibex Data OBI Interface
  input  logic        data_req_i,
  output logic        data_gnt_o,
  output logic        data_rvalid_o,
  input  logic        data_we_i,
  input  logic [3:0]  data_be_i,
  input  logic [31:0] data_addr_i,
  input  logic [31:0] data_wdata_i,
  output logic [31:0] data_rdata_o,
  output logic        data_err_o,

  // AMBA AHB Master 0 Interface
  output logic        hbusreq_o,
  output logic        hlock_o,
  input  logic        hgrant_i,
  output logic [31:0] haddr_o,
  output logic [1:0]  htrans_o,
  output logic        hwrite_o,
  output logic [2:0]  hsize_o,
  output logic [2:0]  hburst_o,
  output logic [31:0] hwdata_o,
  input  logic [31:0] hrdata_i,
  input  logic        hready_i,
  input  logic        hresp_i
);

  typedef enum logic [1:0] {
    ST_IDLE = 2'd0,
    ST_ADDR = 2'd1,
    ST_DATA = 2'd2
  } state_e;

  state_e      state_q;
  logic        is_data_q;
  logic [31:0] addr_q;
  logic        write_q;
  logic [2:0]  size_q;
  logic [31:0] wdata_q;

  // Convert Ibex 4-bit byte-enable + word-aligned addr into AHB HSIZE & byte addr
  logic [2:0]  decoded_hsize;
  logic [1:0]  decoded_boff;
  always_comb begin
    unique case (data_be_i)
      4'b0001: begin decoded_hsize = 3'b000; decoded_boff = 2'b00; end
      4'b0010: begin decoded_hsize = 3'b000; decoded_boff = 2'b01; end
      4'b0100: begin decoded_hsize = 3'b000; decoded_boff = 2'b10; end
      4'b1000: begin decoded_hsize = 3'b000; decoded_boff = 2'b11; end
      4'b0011: begin decoded_hsize = 3'b001; decoded_boff = 2'b00; end
      4'b1100: begin decoded_hsize = 3'b001; decoded_boff = 2'b10; end
      default: begin decoded_hsize = 3'b010; decoded_boff = 2'b00; end
    endcase
  end

  // OBI grants (asserted on the cycle the request is latched into ST_ADDR)
  assign data_gnt_o  = (state_q == ST_IDLE) && data_req_i;
  assign instr_gnt_o = (state_q == ST_IDLE) && !data_req_i && instr_req_i;

  // FSM: IDLE -> ADDR (wait HGRANT & HREADY) -> DATA (wait HREADY) -> IDLE
  always_ff @(posedge clk_i or negedge rst_ni) begin
    if (!rst_ni) begin
      state_q        <= ST_IDLE;
      is_data_q      <= 1'b0;
      addr_q         <= 32'b0;
      write_q        <= 1'b0;
      size_q         <= 3'b010;
      wdata_q        <= 32'b0;
      instr_rvalid_o <= 1'b0;
      instr_rdata_o  <= 32'b0;
      instr_err_o    <= 1'b0;
      data_rvalid_o  <= 1'b0;
      data_rdata_o   <= 32'b0;
      data_err_o     <= 1'b0;
    end else begin
      // Single-cycle response pulses
      instr_rvalid_o <= 1'b0;
      data_rvalid_o  <= 1'b0;

      case (state_q)
        ST_IDLE: begin
          if (data_req_i) begin
            state_q   <= ST_ADDR;
            is_data_q <= 1'b1;
            addr_q    <= {data_addr_i[31:2], decoded_boff};
            write_q   <= data_we_i;
            size_q    <= decoded_hsize;
            wdata_q   <= data_wdata_i;
          end else if (instr_req_i) begin
            state_q   <= ST_ADDR;
            is_data_q <= 1'b0;
            addr_q    <= {instr_addr_i[31:2], 2'b00};
            write_q   <= 1'b0;
            size_q    <= 3'b010;
            wdata_q   <= 32'b0;
          end
        end

        ST_ADDR: begin
          // Address phase completes on posedge when granted & bus is ready
          if (hgrant_i && hready_i) begin
            state_q <= ST_DATA;
          end
        end

        ST_DATA: begin
          // Data phase completes on posedge when HREADY=1 (including cycle 2 of ERROR)
          if (hready_i) begin
            state_q <= ST_IDLE;
            if (is_data_q) begin
              data_rvalid_o <= 1'b1;
              data_rdata_o  <= hrdata_i;
              data_err_o    <= hresp_i;
            end else begin
              instr_rvalid_o <= 1'b1;
              instr_rdata_o  <= hrdata_i;
              instr_err_o    <= hresp_i;
            end
          end
        end

        default: state_q <= ST_IDLE;
      endcase
    end
  end

  // AHB Master Outputs
  assign hbusreq_o = (state_q == ST_ADDR);
  assign hlock_o   = 1'b0;
  assign haddr_o   = addr_q;
  assign htrans_o  = (state_q == ST_ADDR && hgrant_i) ? 2'b10 : 2'b00; // NONSEQ / IDLE
  assign hwrite_o  = write_q;
  assign hsize_o   = size_q;
  assign hburst_o  = 3'b000; // SINGLE
  assign hwdata_o  = wdata_q;

endmodule
