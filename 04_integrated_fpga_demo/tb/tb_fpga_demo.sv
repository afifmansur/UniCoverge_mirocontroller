// ==============================================================================
// UniCoverge Technology - End-to-End FPGA Demo Testbench
// Verifies fpga_top running real boot_firmware.mem:
//   Ibex CPU -> OBI->AHB -> AHB Bus -> AHB->APB Bridge -> APB GPIO -> LEDs
//   Expects led_o == (sw_i ^ btn_i) dynamically!
// ==============================================================================
`timescale 1ns/1ps

module tb_fpga_demo;

  logic       clk_100mhz = 1'b0;
  logic       rst_n;
  logic [3:0] led, sw, btn;

  always #5 clk_100mhz = ~clk_100mhz; // 100 MHz

  fpga_top dut (
    .clk_100mhz_i (clk_100mhz),
    .rst_n_i      (rst_n),
    .led_o        (led),
    .sw_i         (sw),
    .btn_i        (btn)
  );

  int pass_cnt = 0, fail_cnt = 0;
  task automatic check_led(input string name, input logic [3:0] s, input logic [3:0] b);
    sw = s; btn = b;
    repeat (120) @(posedge clk_100mhz); // allow CPU loop to poll & update LEDs
    if (led === (s ^ b)) begin
      $display("[PASS] %s | sw=%b btn=%b -> led=%b", name, s, b, led);
      pass_cnt++;
    end else begin
      $display("[FAIL] %s | sw=%b btn=%b -> exp=%b got=%b", name, s, b, (s^b), led);
      fail_cnt++;
    end
  endtask

  initial begin
    rst_n = 1'b0; sw = 4'b0000; btn = 4'b0000;
    repeat (20) @(posedge clk_100mhz);
    if (led === 4'b0000) begin $display("[PASS] Reset LEDs=0000"); pass_cnt++; end
    else begin $display("[FAIL] Reset LEDs=%b", led); fail_cnt++; end

    rst_n = 1'b1;
    check_led("Switches only (1010)",        4'b1010, 4'b0000);
    check_led("Buttons only  (0101)",        4'b0000, 4'b0101);
    check_led("SW ^ BTN      (1010 ^ 0011)", 4'b1010, 4'b0011);
    check_led("All ON        (1111 ^ 0000)", 4'b1111, 4'b0000);
    check_led("Cancel All    (1111 ^ 1111)", 4'b1111, 4'b1111);

    $display("============================================================");
    $display("  FPGA DEMO SUMMARY: %0d PASSED, %0d FAILED", pass_cnt, fail_cnt);
    if (fail_cnt == 0)
      $display("  STATUS: >>> REAL FPGA DEMO FIRMWARE PASSED <<<");
    else
      $display("  STATUS: >>> FAILED <<<");
    $display("============================================================");
    $finish;
  end

endmodule
