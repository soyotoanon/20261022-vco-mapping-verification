`timescale 1ns/1ps
module tb_analog_setpoint_top;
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
        .sys_clk(clk), .sys_rst_n(rst_n), .adc_d(adc_d), .adc_clk(adc_clk), .adc_otr(1'b0),
        .uart_rx(uart_rx), .uart_tx(uart_tx), .ad7606_db(db), .ad7606_os(os),
        .ad7606_reset(reset), .ad7606_rd_n(rd_n), .ad7606_wr_n(wr_n), .ad7606_cs_n(cs_n),
        .ad7606_stby_n(stby_n), .ad7606_convst(convst), .ad7606_busy(busy),
        .ad7606_frstdata(frstdata), .adc_oeb_n(), .adc_pdn(),
        .da1_data(), .da1_clk(), .da1_wrt(), .da2_data(), .da2_clk(), .da2_wrt(),
        .led_heartbeat(), .led_status(), .seg_sel_n(), .seg_n()
    );

    // Check the actual start preload; digital starts retain the previous bias behavior.
    always @(posedge clk) if (rst_n && dut.pi_enable && !dut.pi_enable_d) begin
        if (dut.digital_mode) begin
            #1; if (dut.pi_out_c!==10000) $fatal(1,"digital startup bias");
        end else begin
            #1; if (dut.pi_out_c!==545 || $signed(dut.pi_integ)!==-4840960)
                $fatal(1,"analog startup not at minimum");
        end
    end
    task check_inhibited;
        begin
            repeat(12) @(negedge clk);
            if (dut.pi_enable!==0 || dut.dac_code_now!==545)
                $fatal(1,"drive while invalid");
        end
    endtask
    task check_off;
        begin
            repeat (12) @(negedge clk);
            if (dut.pi_enable!==0 || dut.loop_arm_r!==0 || dut.dac_code_now!==545)
                $fatal(1,"PI active or drive above minimum while disarmed");
        end
    endtask

    task track(input signed [17:0] value, input [13:0] expected);
        begin
            @(negedge clk); #1; source=value;
            @(posedge convst); @(posedge dut.adc2_valid_pulse); #1;
            if (dut.ch1_raw18!==value) $fatal(1,"Analog input %0d received %0d",value,dut.ch1_raw18);
            @(posedge dut.sp_valid_out); #1;
            if (dut.sp_analog!==expected) $fatal(1,"Analog mapping %0d expected %0d",dut.sp_analog,expected);
            @(posedge clk);
            while (!dut.adc_sample_valid) @(posedge clk);
            #1;
            // Standby maps to zero power but preloads the controller from the PD
            // sample for bumpless restart. Verify both signals separately.
            if (expected==8304) begin
                if (dut.pi_enable!==0 || dut.sp_active!==feedback || dut.target_uw!==0)
                    $fatal(1,"Inactive PI preload or zero-power command");
            end else if (dut.sp_active!==expected || dut.pi_enable!==1)
                $fatal(1,"Active PI setpoint %0d expected %0d",dut.sp_active,expected);
        end
    endtask
    task read_check(input [5:0] addr, input [15:0] expected);
        reg [15:0] value;
        begin
            host.read_reg(addr,"R29C readback",value);
            if (value!==expected) $fatal(1,"UART address %h got %h expected %h",addr,value,expected);
        end
    endtask
    initial begin
        repeat(4) @(negedge clk); #2; rst_n=1;
        repeat(6) @(posedge adc_clk); feedback=9340;
        check_inhibited();
        @(posedge dut.target_ready); // no host traffic since reset
        check_inhibited();
        if (dut.loop_arm_r!==1 || dut.sp_analog!==8304 || dut.target_uw!==0)
            $fatal(1,"driven 0 V at boot must remain armed with zero target");
        track(raw_at_uw(200),8304); read_check(6'h2F,0); // 50 mV is below wake
        check_inhibited();
        track(raw_at_uw(400),8348); read_check(6'h2F,400);
        track(raw_at_uw(800),8392); read_check(6'h2F,800);
        if (os!==3'b111 || stby_n!==1) $fatal(1,"ADC2 mode");
        track(raw_at_uw(20000),10671); read_check(6'h2F,20000);
        track(raw_at_uw(40000),13123); read_check(6'h2F,40000);
        // A 20k open-circuit model and a driven 39.2 mV are both below standby.
        track(411,8304); read_check(6'h2F,0); check_inhibited();
        track(raw_at_uw(1000),8414);
        host.write_reg(6'h2F,35000); read_check(6'h2F,1000);
        read_check(6'h1A,33600); read_check(6'h1B,40305); read_check(6'h19,10000);
        read_check(6'h34,16'hF628); read_check(6'h18,8414);
        host.write_reg(6'h2C,0); read_check(6'h2C,(raw_at_uw(1000) >> 2));
        host.write_reg(6'h18,16'hffff); read_check(6'h18,8414);
        track(raw_at_uw(4000),8761); read_check(6'h18,8761);
        // Low bits still belong to the previous sample until another snapshot.
        host.write_reg(6'h2C,1); read_check(6'h2C,(16'hb000 | (raw_at_uw(1000) & 3)));
        host.write_reg(6'h2C,0); read_check(6'h2C,(raw_at_uw(4000) >> 2));
        host.write_reg(6'h2C,1); read_check(6'h2C,(16'hb000 | (raw_at_uw(4000) & 3)));
        host.write_reg(6'h2C,2); read_check(6'h2C,16'h3244);
        host.write_reg(6'h2C,3); read_check(6'h2C,16'h0300);
        host.write_reg(6'h18,0); read_check(6'h18,8761);
        source=Z0; repeat(4) @(posedge convst);
        if (dut.target_uw!==0 || dut.pi_enable!==0 || dut.dac_code_now!==545 || dut.loop_arm_r!==1) $fatal(1,"Return to 0 mW while still armed");
        track(raw_at_uw(1000),8414); read_check(6'h18,8414);
        frst_pattern=2'b00; source=raw_at_uw(40000);
        @(posedge dut.adc2_fault); check_inhibited();
        read_check(6'h18,8414);
        frst_pattern=2'b10; source=raw_at_uw(1000);
        @(posedge dut.pi_enable); track(raw_at_uw(1000),8414);
        busy_mode=1; @(posedge dut.adc2_fault); check_inhibited();
        host.write_reg(6'h2E,0); check_off();
        busy_mode=0; @(posedge dut.adc2_valid_pulse); check_off();
        host.write_reg(6'h2E,16'hD510); check_off();
        host.write_reg(6'h2E,16'hA501); check_off(); // no digital command yet
        busy_mode=1; @(posedge dut.adc2_fault);
        host.write_reg(6'h2F,40001); host.write_reg(6'h2E,16'hA501); check_off();
        host.write_reg(6'h2F,20000); read_check(6'h2F,20000);
        read_check(6'h18,10671); check_off();
        host.write_reg(6'h2E,16'hA501); read_check(6'h2E,1);
        if (!dut.pi_enable || dut.sp_active!==10671) $fatal(1,"digital independent of CH1");
        host.write_reg(6'h2F,40000); read_check(6'h18,13123);
        host.write_reg(6'h2F,40001); read_check(6'h2F,40000);
        host.write_reg(6'h2F,0); read_check(6'h2F,0);
        if (dut.pi_enable || dut.dac_code_now!==545) $fatal(1,"digital zero drive");
        host.write_reg(6'h2F,100); read_check(6'h18,8315);
        if (!dut.pi_enable) $fatal(1,"digital target cannot inherit the analog gate");
        host.write_reg(6'h2F,1000); read_check(6'h18,8414);
        if (!dut.pi_enable) $fatal(1,"digital update while armed");
        host.write_reg(6'h2E,16'hA510); check_inhibited(); // analog fault still present
        busy_mode=0; source=raw_at_uw(1000); @(posedge dut.pi_enable); track(raw_at_uw(1000),8414);
        force dut.dist_delta=16'sh8000; #1;
        if (dut.sp_final!==0) $fatal(1,"Negative setpoint clamp");
        force dut.dist_delta=16'sh7fff; #1;
        if (dut.sp_final!==16383) $fatal(1,"Positive setpoint clamp");
        force dut.dist_delta=-16'sd100; #1;
        if (dut.sp_final!==8314) $fatal(1,"Signed setpoint disturbance");
        release dut.dist_delta;
        @(negedge clk); rst_n=0; source=raw_at_uw(20000);
        repeat(6) @(negedge clk); rst_n=1;
        @(posedge dut.pi_enable); repeat(5) @(posedge adc_clk);
        if (dut.target_uw!==20000 || dut.sp_active!==10671) $fatal(1,"5 V already present at boot");
        $display("REVISION_PASS analog_setpoint_top");
        $finish;
    end
    initial begin #60000000; $fatal(1,"top test timeout"); end
endmodule
