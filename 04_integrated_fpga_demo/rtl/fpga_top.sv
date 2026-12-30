// ==============================================================================
// UniCoverge Technology - FPGA Demo Top Wrapper (CPU + AHB->APB Bridge + GPIO)
// Module: fpga_top
// Target: Digilent Arty A7-35T (xc7a35tcsg324-1)
//
// Live Hardware Demo Firmware (boot_firmware.mem):
//   - Ibex RV32IMC configures GPIO[3:0] as outputs (LEDs)
//   - Continuously reads GPIO[7:0] = {btn_i[3:0], sw_i[3:0]} via AHB->APB->GPIO
//   - Computes (sw_i ^ btn_i) in the Ibex CPU ALU
//   - Drives led_o[3:0] via AHB->APB->GPIO!
//   Flip any switch or press any button -> LED updates live through the CPU!
// ==============================================================================

`timescale 1ns/1ps

module fpga_top (
  input  logic       clk_100mhz_i,
  input  logic       rst_n_i,
  output logic [3:0] led_o,
  input  logic [3:0] sw_i,
  input  logic [3:0] btn_i
);

  // 100 MHz -> 50 MHz clock divider + BUFG
  logic clk_div = 1'b0;
  always_ff @(posedge clk_100mhz_i) begin
    clk_div <= ~clk_div;
  end

  logic clk_sys;
  assign clk_sys = clk_div; // Vivado automatically promotes clk_sys onto a BUFG

  // 2-FF active-low reset synchronizer
  logic [1:0] rst_sync;
  always_ff @(posedge clk_sys or negedge rst_n_i) begin
    if (!rst_n_i) rst_sync <= 2'b00;
    else          rst_sync <= {rst_sync[0], 1'b1};
  end
  logic rst_sys_n;
  assign rst_sys_n = rst_sync[1];

  // Internal GPIO wires
  logic [31:0] gpio_in, gpio_out, gpio_oe;
  logic        gpio_irq;

  assign gpio_in = {24'b0, btn_i, sw_i};
  assign led_o   = gpio_out[3:0] & gpio_oe[3:0];

  ibex_cpu_bridge_gpio_mcu #(
    .SRAM0_DEPTH (1024),
    .SRAM1_DEPTH (256),
    .INIT_FILE   ("boot_firmware.mem")
  ) u_mcu (
    .clk_i          (clk_sys),
    .rst_ni         (rst_sys_n),
    .fetch_enable_i (1'b1),
    .gpio_in_i      (gpio_in),
    .gpio_out_o     (gpio_out),
    .gpio_oe_o      (gpio_oe),
    .gpio_irq_o     (gpio_irq)
  );

endmodule
