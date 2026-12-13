`timescale 1ns/1ps
module tb_auto_analog;
    reg otr=0;
    `include "zotino_stimulus.vh"
    reg clk=0, rst_n=0;
    always #10 clk=~clk;
    wire adc_clk, uart_rx, uart_tx;
    reg [13:0] adc_d=0, feedback=9200,feedback2=8304;
    always @(adc_clk) #10 adc_d = (adc_clk ? feedback : feedback2) ^ 14'h3fff ^ 14'h2000;
    assign uart_rx=1'b1; // No computer, no serial writes.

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


    time t1,wake1,wake2;
    integer updates1=0, updates2=0, n;
    time prev1,prev2;
    reg checking=0;
    always @(posedge dut.da1_clk) if(checking) begin
        if (updates1 && $time-prev1!=120) $fatal(1,"A missing a DAC update");
        prev1=$time; updates1=updates1+1;
    end
    always @(posedge dut.da2_clk) if(checking) begin
        if (updates2 && $time-prev2!=120) $fatal(1,"B missing a DAC update");
        prev2=$time; updates2=updates2+1;
    end

    task frames(input integer n);
        begin repeat(n) @(posedge convst); #5; end
    endtask
    task verify_state(input reg a, b);
        begin
            frames(4);
            if (dut.pi_enable!==a || dut.u_loop2.enable!==b ||
                (!a && dut.dac_code_now!==545) || (!b && dut.dac_code2_now!==545))
                $fatal(1,"Auto mode got %b/%b, expected %b/%b, outputs %0d/%0d",dut.pi_enable,dut.u_loop2.enable,a,b,dut.dac_code_now,dut.dac_code2_now);
        end
    endtask
    initial begin
        feedback=8304; feedback2=8304; adc2.source2=0;
        repeat(5) @(negedge clk); rst_n=1;
        verify_state(0,0);
        if (!dut.u_loop2.armed || !dut.loop_arm_r[0] || !dut.read_ch2 || dut.u_loop2.calibrated)
            $fatal(1,"boot mode, channel selection or calibration label");
        // Independent voltage thresholds. 80 mV rounds up to 839 codes,
        // 60 mV rounds down to 629 on the bipolar 12.5 V range.
        source=411; adc2.source2=411; verify_state(0,0);
        source=838; adc2.source2=838; verify_state(0,0);
        source=839; verify_state(1,0);
        source=630; adc2.source2=839; verify_state(1,1);
        source=629; adc2.source2=630; verify_state(0,1);
        source=0; adc2.source2=629; verify_state(0,0);
        // Nominal 20k open circuit at ~39 mV, before and after activity.
        source=10250; adc2.source2=10250; verify_state(1,1);
        if (dut.target_uw!==4000 || dut.u_loop2.target!==8786) $fatal(1,"1V loaded DC endpoints");
        source=411; verify_state(0,1);
        adc2.source2=411; verify_state(0,0);
        source=102413; adc2.source2=102413; verify_state(1,1);
        if(dut.target_uw!==40000 || dut.u_loop2.target!==13123) $fatal(1,"10V loaded DC endpoints");
        source=411; adc2.source2=411; verify_state(0,0);
        // Change just after a conversion starts, not at a favorable phase.
        @(posedge convst);#15; t1=$time;
        source=raw_at_uw(1000); adc2.source2=10250;
        fork
          begin @(posedge dut.da1_clk);wake1=$time-t1;end
          begin @(posedge dut.da2_clk);wake2=$time-t1;end
        join
        if(wake1>3200 || wake2>3200 || dut.da1_data<=545 || dut.da2_data<=545)
            $fatal(1,"slow wake or no drive");
        feedback=8414; feedback2=8786;
        verify_state(1,1);
        if(dut.sp_analog!==8414 || dut.u_loop2.target!==8786) $fatal(1,"default codes");
        // Check both complete PI/DAC paths at maximum modelled pin delay.
        // Alternating opposite errors produce a new code on each sample.
        for(n=0;n<1004;n=n+1) begin
            @(negedge adc_clk); #15;
            feedback=n[0]?8412:8416;
            feedback2=n[0]?8789:8783;
            if (n==3) begin checking=1; t1=$time; end
        end
        checking=0;
        if ($time-t1!=120000 || updates1!=1000 || updates2!=1000)
            $fatal(1,"8.333 MSPS dt=%0d A=%0d B=%0d",$time-t1,updates1,updates2);
        feedback=8414; feedback2=8786;
        adc2.source2=0; verify_state(1,0);
        adc2.source2=10250; verify_state(1,1);
        source=0; verify_state(0,1);
        source=raw_at_uw(1000); verify_state(1,1);
        feedback2=8304;frames(60);
        if(!dut.u_loop2.lost || !dut.u_loop2.frozen || dut.frozen) $fatal(1,"independent loss");
        adc2.source2=0;verify_state(1,0);
        feedback2=8786;adc2.source2=10250;verify_state(1,1);
        feedback2=16383;verify_state(1,0);
        feedback2=8786;verify_state(1,0);
        adc2.source2=0;verify_state(1,0);
        adc2.source2=10250;verify_state(1,1);
        // An already driven setpoint must work on power-up after ADC initialization.
        @(negedge clk);rst_n=0;
        repeat(6) @(negedge clk); rst_n=1;
        repeat(18) begin
            @(negedge clk);
            if(dut.pi_enable || dut.u_loop2.enable || (dut.adc2_ready!==0))
                $fatal(1,"feedback before ADC init");
        end
        verify_state(1,1);
        source=0;adc2.source2=0;verify_state(0,0);
        $display("REVISION_PASS dual_PI_1000_updates_per_120us no_UART boot_zero boot_high CH1_839_629 CH2_839_629 dual_shunt_411_at_start_and_after_activity dark_zero PD_rail_rearm first_changed_DAC_ns=%0d/%0d",wake1,wake2);
        $finish;
    end
    initial begin #900000;$fatal(1,"timeout");end
endmodule
