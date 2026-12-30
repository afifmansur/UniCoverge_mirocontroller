`timescale 1ns/1ps   // 1 time unit = 1 ns, simulator precision = 1 ps

// ============================================================
// TESTBENCH for an APB GPIO peripheral.
// A testbench has no ports: it creates the "outside world"
// (clock, reset, CPU bus, pins) and checks how the chip reacts.
// ============================================================
module tb_apb_gpio;

    // ---------- Register addresses (the GPIO's "mailboxes") ----------
    localparam logic [5:0]
        REG_DIR     = 6'h00,   // 1 = pin is output, 0 = pin is input
        REG_DATAOUT = 6'h04,   // value driven on output pins
        REG_DATAIN  = 6'h08,   // read-only: value seen on input pins
        REG_INTEN   = 6'h0C,   // interrupt enable per pin
        REG_INTSTAT = 6'h10,   // pending interrupts (write 1 to clear)
        REG_INTTYPE = 6'h14;   // 1 = edge-triggered, 0 = level-triggered

    // ---------- APB bus signals (CPU side) ----------
    logic        pclk;      // bus clock
    logic        presetn;   // active-low reset
    logic [5:0]  paddr;     // address of the register to access
    logic        psel;      // "this peripheral is selected"
    logic        penable;   // second phase of a transfer
    logic        pwrite;    // 1 = write, 0 = read
    logic [31:0] pwdata;    // data going TO the chip (write)
    logic [31:0] prdata;    // data coming FROM the chip (read)
    logic        pready;    // chip says "transfer finished"
    logic        pslverr;   // chip says "error happened"

    // ---------- GPIO pin signals (outside world side) ----------
    logic [31:0] gpio_in;   // values we drive INTO the chip's pins
    logic [31:0] gpio_out;  // values the chip drives OUT
    logic [31:0] gpio_oe;   // output enable: 1 = pin is driving
    logic        irq;       // interrupt line to the CPU

    logic [31:0] read_val;  // holds the result of the last bus read

    int pass_count = 0;     // how many checks passed
    int fail_count = 0;     // how many checks failed

    // ---------- Connect the chip under test (DUT) ----------
    apb_gpio dut (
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

    // ---------- Clock generation ----------
    // Flip the clock every 5 ns -> 10 ns period = 100 MHz.
    initial pclk = 1'b0;
    always #5 pclk = ~pclk;

    // ============================================================
    // HELPER TASKS (reusable "functions" for the tests)
    // ============================================================

    // check_value: compare actual vs expected, print PASS or FAIL.
    task automatic check_value(
        input string       test_name,   // label shown in the log
        input logic [31:0] actual,      // what the chip gave us
        input logic [31:0] expected     // what it should have given
    );
        begin
            // === (not ==) also catches X/Z unknown values
            if (actual === expected) begin
                pass_count++;
                $display("[PASS] %s", test_name);
            end else begin
                fail_count++;
                $display(
                    "[FAIL] %s: expected=%08h actual=%08h",
                    test_name, expected, actual
                );
            end
        end
    endtask

    // apb_write: perform one APB write transfer.
    // Phases: SETUP (psel=1, penable=0) -> ACCESS (penable=1) -> IDLE.
    task automatic apb_write(
        input logic [5:0]  addr,
        input logic [31:0] data
    );
        begin
            // --- SETUP phase: put address/data on the bus ---
            @(negedge pclk);          // change signals on falling edge (safe)
            paddr   = addr;
            pwdata  = data;
            pwrite  = 1'b1;           // it's a write
            psel    = 1'b1;           // select the peripheral
            penable = 1'b0;           // not enabled yet

            // --- ACCESS phase: enable the transfer ---
            @(negedge pclk);
            penable = 1'b1;

            // --- Completion: chip samples on the rising edge ---
            @(posedge pclk);
            if (pready !== 1'b1 || pslverr !== 1'b0)
                $fatal(1, "Unexpected APB write response");

            // --- IDLE: release the bus ---
            @(negedge pclk);
            psel    = 1'b0;
            penable = 1'b0;
            pwrite  = 1'b0;
        end
    endtask

    // apb_read: perform one APB read transfer, return data.
    task automatic apb_read(
        input  logic [5:0]  addr,
        output logic [31:0] data
    );
        begin
            // --- SETUP phase ---
            @(negedge pclk);
            paddr   = addr;
            pwrite  = 1'b0;           // it's a read
            psel    = 1'b1;
            penable = 1'b0;

            // --- ACCESS phase ---
            @(negedge pclk);
            penable = 1'b1;

            // --- Completion: check response, capture read data ---
            @(posedge pclk);
            if (pready !== 1'b1 || pslverr !== 1'b0)
                $fatal(1, "Unexpected APB read response");

            data = prdata;            // grab data from the chip

            // --- IDLE ---
            @(negedge pclk);
            psel    = 1'b0;
            penable = 1'b0;
        end
    endtask

    // ---------- Watchdog: kill the sim if it hangs ----------
    initial begin
        #100000;                       // 100 us
        $fatal(1, "Simulation timeout");
    end

    // ============================================================
    // MAIN TEST SEQUENCE
    // ============================================================
    initial begin
        $dumpfile("dump.vcd");         // waveform file for viewing
        $dumpvars(0, tb_apb_gpio);     // record all signals

        // ---------- Initialize everything, hold reset ----------
        presetn = 1'b0;                // reset ACTIVE (low)
        paddr   = '0;
        psel    = 1'b0;
        penable = 1'b0;
        pwrite  = 1'b0;
        pwdata  = '0;
        gpio_in = '0;

        repeat (3) @(negedge pclk);    // hold reset for 3 clocks
        presetn = 1'b1;                // release reset
        repeat (2) @(negedge pclk);    // let things settle

        $display("=== GPIO VERIFICATION START ===");

        // ---------- TEST 1: Reset values ----------
        check_value("Reset: all pins are inputs", gpio_oe, 0);
        check_value("Reset: output data is zero", gpio_out, 0);
        check_value("Reset: IRQ is low", {31'b0, irq}, 0);
        // {31'b0, irq} pads the 1-bit irq into a 32-bit value

        // ---------- TEST 2: Direction register ----------
        apb_write(REG_DIR, 32'h0000_FFFF);   // make low 16 pins outputs
        apb_read(REG_DIR, read_val);         // read it back

        check_value(
            "Direction register readback",
            read_val, 32'h0000_FFFF
        );

        check_value(
            "Direction controls output enable",
            gpio_oe, 32'h0000_FFFF           // gpio_oe must follow DIR
        );

        // ---------- TEST 3: Output data register ----------
        apb_write(REG_DATAOUT, 32'h0000_A5A5);
        apb_read(REG_DATAOUT, read_val);

        check_value(
            "Output register readback",
            read_val, 32'h0000_A5A5
        );

        check_value(
            "GPIO output value",
            gpio_out, 32'h0000_A5A5          // value appears on pins
        );

        // ---------- TEST 4: Input path (synchronizer) ----------
        @(negedge pclk);
        gpio_in = 32'h1234_0000;             // drive the input pins
        repeat (4) @(negedge pclk);          // wait for synchronizer delay

        apb_read(REG_DATAIN, read_val);
        check_value(
            "Synchronized input readback",
            read_val, 32'h1234_0000
        );

        // ---------- TEST 5: DATAIN is read-only ----------
        apb_write(REG_DATAIN, 32'hFFFF_FFFF);   // try to overwrite it
        apb_read(REG_DATAIN, read_val);

        check_value(
            "Write to DATAIN is ignored",
            read_val, 32'h1234_0000             // must be unchanged
        );

        check_value(
            "Disabled interrupts remain inactive",
            {31'b0, irq}, 0                     // INTEN=0 -> no irq
        );

        // ---------- TEST 6: Rising-edge interrupt on GPIO 20 ----------
        // First drive all inputs LOW so a later rise is a real edge.
        @(negedge pclk);
        gpio_in = 32'h0000_0000;
        repeat (4) @(negedge pclk);

        apb_write(REG_INTTYPE, 32'h0010_0000);  // bit 20: edge mode
        apb_write(REG_INTEN,   32'h0010_0000);  // bit 20: enabled
        apb_write(REG_INTSTAT, 32'hFFFF_FFFF);  // clear any old status

        @(negedge pclk);
        gpio_in[20] = 1'b1;                     // pin 20: 0 -> 1 (rising edge)
        repeat (4) @(negedge pclk);

        check_value(
            "Rising edge asserts IRQ",
            {31'b0, irq}, 1
        );

        apb_read(REG_INTSTAT, read_val);
        check_value(
            "Interrupt status identifies GPIO 20",
            read_val, 32'h0010_0000             // only bit 20 pending
        );

        // ---------- TEST 7: Writing 0 must NOT clear status ----------
        // INTSTAT is "write-1-to-clear" (W1C): only 1s clear bits.
        apb_write(REG_INTSTAT, 32'h0000_0000);
        check_value(
            "Writing zero preserves interrupt",
            {31'b0, irq}, 1
        );

        // ---------- TEST 8: Writing 1 clears the bit ----------
        apb_write(REG_INTSTAT, 32'h0010_0000);
        check_value(
            "Writing one clears interrupt",
            {31'b0, irq}, 0
        );

        // Pin 20 is still high, but an EDGE interrupt needs a new 0->1.
        repeat (4) @(negedge pclk);
        check_value(
            "Held-high input does not retrigger edge IRQ",
            {31'b0, irq}, 0
        );

        // ---------- TEST 9: A new edge retriggers ----------
        @(negedge pclk);
        gpio_in[20] = 1'b0;                     // go low...
        repeat (4) @(negedge pclk);

        gpio_in[20] = 1'b1;                     // ...and rise again
        repeat (4) @(negedge pclk);

        check_value(
            "Second rising edge retriggers IRQ",
            {31'b0, irq}, 1
        );

        // ---------- TEST 10: High-level interrupt on GPIO 21 ----------
        apb_write(REG_INTEN, 32'h0000_0000);    // disable all while reconfiguring

        @(negedge pclk);
        gpio_in = 32'h0000_0000;                // all inputs low
        repeat (4) @(negedge pclk);

        apb_write(REG_INTSTAT, 32'hFFFF_FFFF);  // clear all status
        apb_write(REG_INTTYPE, 32'h0000_0000);  // level mode for all pins
        apb_write(REG_INTEN,   32'h0020_0000);  // enable only pin 21

        @(negedge pclk);
        gpio_in[21] = 1'b1;                     // pin 21 goes high
        repeat (4) @(negedge pclk);

        check_value(
            "High-level input asserts IRQ",
            {31'b0, irq}, 1
        );

        // Clear while pin is STILL high: level interrupt must come back.
        apb_write(REG_INTSTAT, 32'h0020_0000);
        repeat (3) @(negedge pclk);

        check_value(
            "Active level reasserts IRQ after clear",
            {31'b0, irq}, 1
        );

        // Now remove the source (pin low), then clear for good.
        @(negedge pclk);
        gpio_in[21] = 1'b0;
        repeat (4) @(negedge pclk);

        apb_write(REG_INTSTAT, 32'h0020_0000);
        repeat (3) @(negedge pclk);

        check_value(
            "Inactive level allows IRQ to stay cleared",
            {31'b0, irq}, 0
        );

        // ---------- TEST 11: Setup phase must not commit a write ----------
        // Drive only the SETUP phase (penable=0) of a write to DATAOUT.
        @(negedge pclk);
        paddr   = REG_DATAOUT;
        pwdata  = 32'hDEAD_BEEF;
        psel    = 1'b1;
        pwrite  = 1'b1;
        penable = 1'b0;                         // still setup phase

        @(posedge pclk);
        #1;                                     // tiny delay after the edge
        check_value(
            "Setup phase does not update output",
            gpio_out, 32'h0000_A5A5             // still the old value
        );

        // Finish this transaction normally so the bus returns to idle.
        @(negedge pclk);
        penable = 1'b1;

        @(negedge pclk);
        psel    = 1'b0;
        penable = 1'b0;
        pwrite  = 1'b0;

        // ---------- TEST 12: Unmapped address ----------
        // 0x3C has no register; this design returns 0 for it.
        apb_read(6'h3C, read_val);
        check_value("Unmapped read returns zero", read_val, 0);

        // ---------- TEST 13: Interrupt / clear collision ----------
        // Scenario: GPIO 20 is pending and being cleared at the exact
        // moment GPIO 21 gets a NEW edge. The new one must not be lost.
        $display("=== INTERRUPT / CLEAR COLLISION TEST ===");

        // Disable interrupts and settle all inputs low.
        apb_write(REG_INTEN, 32'h0000_0000);

        @(negedge pclk);
        gpio_in = 32'h0000_0000;
        repeat (4) @(negedge pclk);

        // Clear old status.
        apb_write(REG_INTSTAT, 32'hFFFF_FFFF);

        // Configure GPIO 20 and 21 as rising-edge interrupts.
        apb_write(REG_INTTYPE, 32'h0030_0000);
        apb_write(REG_INTEN,   32'h0030_0000);

        // Create the first interrupt on GPIO 20.
        @(negedge pclk);
        gpio_in[20] = 1'b1;
        repeat (4) @(negedge pclk);

        // Confirm only bit 20 is pending (starting condition).
        apb_read(REG_INTSTAT, read_val);

        if (read_val !== 32'h0010_0000)
            $fatal(1, "Collision test setup failed");

        // Raise GPIO 21. Its synchronized edge is detected on the
        // same rising clock edge that completes the W1C write below.
        @(negedge pclk);
        gpio_in[21] = 1'b1;

        // Clear ONLY GPIO 20 while GPIO 21's event arrives.
        apb_write(REG_INTSTAT, 32'h0010_0000);

        // GPIO 21 must still be pending afterwards.
        apb_read(REG_INTSTAT, read_val);

        check_value(
            "New GPIO 21 interrupt survives GPIO 20 clear",
            read_val,
            32'h0020_0000
        );

        // ---------- Final report ----------
        $display("================================");
        $display("PASS COUNT = %0d", pass_count);
        $display("FAIL COUNT = %0d", fail_count);

        if (fail_count != 0)
            $fatal(1, "GPIO VERIFICATION FAILED");  // stop with error

        $display("ALL GPIO CHECKS PASSED");
        $display("================================");

        $finish;                                    // end the simulation
    end

endmodule
