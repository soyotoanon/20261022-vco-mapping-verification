`timescale 1ns/1ps
module tb_f624;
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
    // 20 ns ADC capture + 20 ns controller + 60 ns DAC pipeline.
    // Compare the committed DAC code to the controller for the SAME sample.
    // With D active, even a zero-error light step can still be settling.
    task cycles(input integer count);
        begin repeat(count) @(posedge adc_clk); #105; end
    endtask
    initial begin
        repeat(4) @(negedge clk); #2; rst_n=1; feedback=8304;
        @(posedge dut.target_ready);
        if(dut.live_status[12] !== (`CH1_SHUNT_OHM == 20000)) $fatal(1,"shunt profile");
        source=raw_at_uw(4000);
        @(posedge dut.pi_enable);
        cycles(12); feedback=8761;
        cycles(50);
        if(dut.sp_active!==8761 || dut.dac_code_now<=545 || dut.dac_code_now>=15851 || dut.frozen)
            $fatal(1,"unable to establish test point");
        if (dut.dac_code_now !== dut.pi_out) $fatal(1,"final light code not committed");
        held=dut.dac_code_now; held_i=dut.pi_integ;
        feedback=8304;
        for(k=1;k<=8334;k=k+1) begin
            cycles(1);
            if (dut.dac_code_now!==held || dut.pi_integ!==held_i || dut.pi_out!==held || !dut.frozen)
                $fatal(1,"dark sample %0d, DAC %0d expected %0d, PI %0d, I %0d expected %0d, frozen %b",k,dut.dac_code_now,held,dut.pi_out,dut.pi_integ,held_i,dut.frozen);
            if (dut.light_lost !== (k>=427)) $fatal(1,"alarm timing %0d",k);
        end
        $display("DARK before=%0d after_1ms=%0d lost=%b frozen=%b",held,dut.dac_code_now,dut.light_lost,dut.frozen);
        feedback=8761; cycles(13);
        if(!dut.frozen) $fatal(1,"premature reset");
        feedback=8304; cycles(2); feedback=8761; cycles(14);
        if(dut.light_lost || dut.frozen || dut.dac_code_now!==held) $fatal(1,"recovery");
        feedback=8751; cycles(5);
        if(dut.dac_code_now<=held) $fatal(1,"PI did not resume");
        feedback=8761; cycles(10);
        held=dut.dac_code_now; feedback=8304; cycles(5);
        if(dut.light_lost || !dut.frozen || dut.pi_out!==held) $fatal(1,"brief dip");
        feedback=8761; cycles(20);
        if(dut.frozen) $fatal(1,"brief dip failed to recover");
        host.write_reg(6'h24,2); cycles(8);
        if(dut.dist_delta!==0 || dut.sp_active!==8761) $fatal(1,"disabled square");
        host.write_reg(6'h24,3); host.write_reg(6'h23,1); cycles(5000);
        if(dut.dist_delta===0) $fatal(1,"no sine stimulus");
        host.write_reg(6'h23,0); cycles(10);
        if(dut.dist_delta!==0 || dut.sp_active!==8761) $fatal(1,"residual sine");
        otr=1; cycles(3); otr=0; cycles(4);
        if(!dut.live_status[1]) $fatal(1,"missing overrange");
        host.write_reg(0,16'h201);host.write_reg(0,1);cycles(5);
        if(dut.live_status[1]) $fatal(1,"sticky overrange");
        otr=1;cycles(4);host.write_reg(0,16'h201);host.write_reg(0,1);cycles(5);
        if(!dut.live_status[1]) $fatal(1,"persistent overrange lost");
        otr=0;
        source=raw_at_uw(40000); cycles(80);
        if(!dut.live_status[2]) $fatal(1,"expected saturation");
        host.write_reg(6'h2E,0);cycles(10);
        if(dut.live_status[3:2]!==0 || dut.dac_code_now!==545) $fatal(1,"stale saturation while off");
        feedback=8304; source=raw_at_uw(4000); cycles(30);
        host.write_reg(6'h2E,16'hA501); cycles(670);
        if(!dut.startup_timeout || dut.dac_code_now!==545 || !dut.frozen) $fatal(1,"no-light startup");
        feedback=8761; cycles(20);
        if(dut.startup_timeout || dut.frozen || !dut.pi_enable) $fatal(1,"failed to reacquire after timeout");
        feedback=8304;cycles(500);source=Z0;cycles(24);
        if(dut.pi_enable || dut.dac_code_now!==545 || dut.frozen) $fatal(1,"zero must override hold");
        feedback=8348;source=raw_at_uw(400);cycles(500);
        if(dut.frozen || !dut.pi_enable || dut.sp_active!==8348) $fatal(1,"0.4mW false trip");
        feedback=8304;cycles(500);
        if(!dut.frozen || dut.startup_timeout) $fatal(1,"0.4mW not protected");
        feedback=8348;cycles(20);
        if(dut.frozen) $fatal(1,"0.4mW not restored");
        feedback=8304;cycles(500);
        host.write_reg(6'h2E,0);feedback=8348;cycles(20);
        if(dut.pi_enable || dut.dac_code_now!==545) $fatal(1,"manual stop overridden");
        $display("REVISION_PASS F630 dark_427 bright_14 darkness recovery startup low_power disarm OTR saturation disturbance");
        $finish;
    end
    initial begin #60000000; $fatal(1,"timeout"); end
endmodule
