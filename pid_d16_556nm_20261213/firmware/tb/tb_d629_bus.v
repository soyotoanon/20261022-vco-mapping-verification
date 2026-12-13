`timescale 1ns/1ps
module tb_d629_bus;
    reg otr=0;
    `include "zotino_stimulus.vh"
    reg clk=0, rst_n=0;
    always #10 clk=~clk;
    wire adc_clk, uart_rx, uart_tx;
    reg [13:0] adc_d=0, feedback=9200;
    always @(adc_clk) #2 adc_d = (adc_clk ? feedback : 14'd10200) ^ 14'h3fff ^ 14'h2000;
    revision_uart_host host(uart_rx, uart_tx);

    wire [15:0] db;
    wire [2:0] os;
    wire reset, rd_n, wr_n, cs_n, convst, stby_n, busy, frstdata;
    reg signed [17:0] source=Z0;
    reg [1:0] busy_mode=0, frst_pattern=2'b10;
    // Check the physical UART and both ADCs together.
    ad7606c18_model #(.BUSY_CYCLES(32)) adc2(clk, rst_n, reset, cs_n, wr_n, rd_n, convst,
                         db, source, busy_mode, frst_pattern, 5'd0, busy, frstdata);
    light_lock_top #(.SIM_FAST(1)) dut(
        .sys_clk(clk), .sys_rst_n(rst_n), .adc_d(adc_d), .adc_clk(adc_clk), .adc_otr(otr),
        .uart_rx(uart_rx), .uart_tx(uart_tx), .ad7606_db(db), .ad7606_os(os),
        .ad7606_reset(reset), .ad7606_rd_n(rd_n), .ad7606_wr_n(wr_n), .ad7606_cs_n(cs_n),
        .ad7606_stby_n(stby_n), .ad7606_convst(convst), .ad7606_busy(busy),
        .ad7606_frstdata(frstdata), .adc_oeb_n(), .adc_pdn(),
        .da1_data(), .da1_clk(), .da1_wrt(), .da2_data(), .da2_clk(), .da2_wrt(),
        .led_heartbeat(), .led_status(), .seg_sel_n(), .seg_n()
    );

    reg [13:0] held;
    reg signed [31:0] held_i;
    integer k;
    task cycles(input integer count);
        begin repeat(count) @(posedge adc_clk); #65; end
    endtask

    task cfgwrite(input [15:0] data);
      begin
        host.uart_send_byte(8'hC5);host.uart_send_byte(8'h12);host.uart_send_byte(8'h50);
        host.uart_send_byte(data[7:0]);host.uart_send_byte(data[15:8]);
        host.uart_send_byte(8'h5C);host.uart_send_byte(8'hC5);host.uart_send_byte(8'hC5);
        cycles(8);
      end
    endtask
    reg [15:0] v;

    task check_profile;
      begin
        host.read_reg(8'h51,"profile",v); if(v!==16'hF630) $fatal(1,"profile ID");
        host.read_reg(8'h50,"D/L",v); if(v!==16'h03E8) $fatal(1,"D16 filter");
        host.read_reg(8'h1a,"P",v); if(v!==33600) $fatal(1,"P");
        host.read_reg(8'h1b,"I",v); if(v!==40305) $fatal(1,"I");
        host.read_reg(8'h46,"P2",v); if(v!==35072) $fatal(1,"CH2 P");
        host.read_reg(8'h47,"I2",v); if(v!==52232) $fatal(1,"CH2 I");
      end
    endtask
    task check_d;
      begin
        feedback=8530; cycles(90);
        if(!dut.pi_enable || !dut.u_pi.primed || dut.u_pi.d_corr!==0) $fatal(1,"not primed");
        feedback=8594;
        @(posedge dut.u_pi.tick); while(dut.adc_sample!=8594) @(posedge dut.u_pi.tick);
        repeat(4) @(posedge clk); #1;
        if($signed(dut.u_pi.d_corr) !== -464) $fatal(1,"D16 first correction expected -464 got %d",dut.u_pi.d_corr);
        feedback=8530;cycles(90);
      end
    endtask
    initial begin
      repeat(4) @(negedge clk); #2; rst_n=1; feedback=8530;
      cycles(30);check_profile();
      if(dut.pi_enable || dut.dac_code_now!==545 || dut.dac_code2_now!==545) $fatal(1,"idle");
      source=raw_at_uw(2000); repeat(8) @(posedge convst); cycles(12);
      if(dut.sp_active!==8530) $fatal(1,"analog setpoint");
      check_d();
      cfgwrite(16'h0420);if(dut.d_cfg!==11'h3e8) $fatal(1,"changed D while armed");
      source=Z0;repeat(7) @(posedge convst);cycles(12);
      if(dut.pi_enable || dut.dac_code_now!==545 || dut.u_pi.primed) $fatal(1,"analog stop");
      host.write_reg(8'h2E,16'hD510); host.write_reg(8'h2F,16'd2000);cycles(60);
      if(!dut.target_ready) $fatal(1,"target");
      host.write_reg(8'h50,16'h0420);cycles(8);if(dut.d_cfg!==11'h3e8) $fatal(1,"wrong opcode");
      host.write_reg(8'h2E,16'hA501);cycles(20);check_d();
      cfgwrite(16'h0380);if(dut.d_cfg!==11'h3e8) $fatal(1,"armed write");
      host.write_reg(8'h2E,16'd0);cycles(10);
      cfgwrite(16'h0780);if(dut.d_cfg!==11'h3e8) $fatal(1,"invalid L");
      cfgwrite(16'h0380);if(dut.d_cfg!==11'h380) $fatal(1,"disarmed write");
      cfgwrite(16'h0000);if(dut.d_cfg!==0) $fatal(1,"PI only");
      cfgwrite(16'h03E8);host.write_reg(8'h2E,16'hA510);cycles(12);
      if(dut.d_cfg!==11'h3E8 || dut.digital_mode) $fatal(1,"analog resume");
      $display("REVISION_PASS F630 D16 auto analog, UART and digital, derivative, STOP, CH2 unchanged");
      $finish;
    end
    initial begin #40000000; $fatal(1,"timeout");end
endmodule
