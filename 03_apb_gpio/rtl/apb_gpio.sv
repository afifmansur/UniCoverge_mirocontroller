`timescale 1ns/1ps   // 1 time unit = 1 ns, simulator precision = 1 ps

// ============================================================
// APB GPIO peripheral (the chip being tested, a.k.a. the DUT).
// A CPU talks to it over the APB bus to:
//   - choose which pins are inputs/outputs
//   - drive output values
//   - read input values
//   - set up and clear interrupts
// ============================================================
module apb_gpio #(
    parameter int ADDR_WIDTH = 6,     // address bus width (64 bytes of space)
    parameter int DATA_WIDTH = 32,    // data bus width
    parameter int NUM_GPIOS  = 32     // number of GPIO pins
)(
    // ---------- Clock and reset ----------
    input  logic                  pclk_i,      // bus clock
    input  logic                  presetn_i,   // active-low reset

    // ---------- APB bus inputs (from the CPU) ----------
    input  logic [ADDR_WIDTH-1:0] paddr_i,     // register address
    input  logic                  psel_i,      // peripheral selected
    input  logic                  penable_i,   // access phase flag
    input  logic                  pwrite_i,    // 1 = write, 0 = read
    input  logic [DATA_WIDTH-1:0] pwdata_i,    // write data

    // ---------- APB bus outputs (to the CPU) ----------
    output logic [DATA_WIDTH-1:0] prdata_o,    // read data
    output logic                  pready_o,    // transfer done
    output logic                  pslverr_o,   // transfer error

    // ---------- GPIO pins ----------
    input  logic [NUM_GPIOS-1:0]  gpio_in_i,   // values coming in from the pins
    output logic [NUM_GPIOS-1:0]  gpio_out_o,  // values driven out to the pins
    output logic [NUM_GPIOS-1:0]  gpio_oe_o,   // output enable per pin
    output logic                  irq_o        // interrupt line to the CPU
);

    // ---------- Register addresses ----------
    localparam logic [ADDR_WIDTH-1:0]
        REG_DIR     = 6'h00,   // 1 = output, 0 = input
        REG_DATAOUT = 6'h04,   // value to drive on output pins
        REG_DATAIN  = 6'h08,   // read-only: input pin values
        REG_INTEN   = 6'h0C,   // interrupt enable per pin
        REG_INTSTAT = 6'h10,   // pending interrupts (write 1 to clear)
        REG_INTTYPE = 6'h14;   // 1 = edge, 0 = level

    // ---------- Storage for the registers ----------
    // (DATAIN has no register: it reads the synchronized input directly.)
    logic [NUM_GPIOS-1:0] reg_dir;
    logic [NUM_GPIOS-1:0] reg_dataout;
    logic [NUM_GPIOS-1:0] reg_inten;
    logic [NUM_GPIOS-1:0] reg_intstat;
    logic [NUM_GPIOS-1:0] reg_inttype;

    // ---------- Input synchronizer / edge-detect pipeline ----------
    logic [NUM_GPIOS-1:0] gpio_in_sync1;   // stage 1: first flip-flop
    logic [NUM_GPIOS-1:0] gpio_in_sync2;   // stage 2: safe, stable value
    logic [NUM_GPIOS-1:0] gpio_in_prev;    // previous value of stage 2

    // ============================================================
    // INPUT SYNCHRONIZER
    // The outside world is not aligned to our clock. Passing the
    // signal through two flip-flops avoids metastability glitches.
    // The third stage (prev) remembers the last value so we can
    // detect a 0 -> 1 edge by comparing sync2 with prev.
    // ============================================================
    always_ff @(posedge pclk_i or negedge presetn_i) begin
        if (!presetn_i) begin
            // Reset: clear the whole pipeline.
            gpio_in_sync1 <= '0;
            gpio_in_sync2 <= '0;
            gpio_in_prev  <= '0;
        end else begin
            gpio_in_sync1 <= gpio_in_i;        // capture raw pin
            gpio_in_sync2 <= gpio_in_sync1;    // second stage
            gpio_in_prev  <= gpio_in_sync2;    // history for edge detect
        end
    end

    // ============================================================
    // APB RESPONSE
    // Zero-wait-state: always ready, never an error.
    // ============================================================
    assign pready_o  = 1'b1;
    assign pslverr_o = 1'b0;

    // ============================================================
    // INTERRUPT EVENT DETECTION (combinational)
    // ============================================================

    // New interrupt events detected in the current clock cycle.
    logic [NUM_GPIOS-1:0] irq_events;

    // Bits that software wants to clear (from a write to INTSTAT).
    logic [NUM_GPIOS-1:0] irq_clear_mask;

    always_comb begin
        irq_events     = '0;     // default: no events
        irq_clear_mask = '0;     // default: nothing to clear

        // Check every pin one by one.
        for (int i = 0; i < NUM_GPIOS; i++) begin
            if (reg_inten[i]) begin                 // only enabled pins
                if (reg_inttype[i]) begin
                    // EDGE mode: event only when the pin just rose
                    // (high now, low on the previous cycle).
                    irq_events[i] =
                        gpio_in_sync2[i] && !gpio_in_prev[i];
                end else begin
                    // LEVEL mode: event for as long as the pin is high.
                    irq_events[i] = gpio_in_sync2[i];
                end
            end
        end

        // Clear request: a write to INTSTAT during the access phase.
        // Only the bits written as 1 are cleared (write-1-to-clear).
        if (psel_i && penable_i && pwrite_i &&
            (paddr_i == REG_INTSTAT)) begin
            irq_clear_mask = pwdata_i[NUM_GPIOS-1:0];
        end
    end

    // ============================================================
    // REGISTER WRITES + INTERRUPT STATUS UPDATE (sequential)
    // ============================================================
    always_ff @(posedge pclk_i or negedge presetn_i) begin
        if (!presetn_i) begin
            // Reset: all registers to 0 (all pins inputs, no interrupts).
            reg_dir     <= '0;
            reg_dataout <= '0;
            reg_inten   <= '0;
            reg_intstat <= '0;
            reg_inttype <= '0;
        end else begin

            // INTSTAT update in ONE assignment:
            //   (old status with cleared bits removed) OR (new events).
            // Because new events are OR-ed in last, a new event wins over
            // a clear on the same bit, so interrupts are never lost.
            reg_intstat <=
                (reg_intstat & ~irq_clear_mask) | irq_events;

            // Normal register write: only in the access phase.
            if (psel_i && penable_i && pwrite_i) begin
                case (paddr_i)
                    REG_DIR:
                        reg_dir <= pwdata_i[NUM_GPIOS-1:0];

                    REG_DATAOUT:
                        reg_dataout <= pwdata_i[NUM_GPIOS-1:0];

                    REG_INTEN:
                        reg_inten <= pwdata_i[NUM_GPIOS-1:0];

                    REG_INTTYPE:
                        reg_inttype <= pwdata_i[NUM_GPIOS-1:0];

                    // INTSTAT is handled above using irq_clear_mask.
                    // DATAIN and unknown addresses: writes ignored.
                    default: ;
                endcase
            end
        end
    end

    // ============================================================
    // APB READ MULTIPLEXER
    // Chooses which register's value to put on prdata_o.
    // ============================================================
    always_comb begin
        prdata_o = '0;                 // default: read returns 0

        if (psel_i && !pwrite_i) begin
            case (paddr_i)
                REG_DIR:
                    prdata_o[NUM_GPIOS-1:0] = reg_dir;

                REG_DATAOUT:
                    prdata_o[NUM_GPIOS-1:0] = reg_dataout;

                REG_DATAIN:
                    prdata_o[NUM_GPIOS-1:0] = gpio_in_sync2;   // synchronized pins

                REG_INTEN:
                    prdata_o[NUM_GPIOS-1:0] = reg_inten;

                REG_INTSTAT:
                    prdata_o[NUM_GPIOS-1:0] = reg_intstat;

                REG_INTTYPE:
                    prdata_o[NUM_GPIOS-1:0] = reg_inttype;

                default:
                    prdata_o = '0;     // unmapped address reads as 0
            endcase
        end
    end

    // ============================================================
    // OUTPUTS TO THE PINS AND THE CPU
    // ============================================================
    assign gpio_out_o = reg_dataout;   // DATAOUT drives the pins
    assign gpio_oe_o  = reg_dir;       // DIR is the output enable
    assign irq_o      = |reg_intstat;  // IRQ is high if ANY status bit is set

endmodule
