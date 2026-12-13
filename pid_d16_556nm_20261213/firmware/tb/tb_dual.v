`timescale 1ns/1ps
module tb_dual;
    reg otr=0;
    `include "zotino_stimulus.vh"
    reg clk=0, rst_n=0;
    always #10 clk=~clk;
    wire adc_clk, uart_rx, uart_tx;
    reg [13:0] adc_d=0, feedback=9200,feedback2=8304;
    always @(adc_clk) #2 adc_d = (adc_clk ? feedback : feedback2) ^ 14'h3fff ^ 14'h2000;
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

    wire [15:0] g_db;
    wire [2:0] g_os;
    wire g_reset, g_rd_n, g_wr_n, g_cs_n, g_convst, g_stby_n, g_busy, g_frstdata;


    // Check the physical UART and both ADCs together.
    ad7606c18_model #(.BUSY_CYCLES(32)) g_adc2(clk, rst_n, g_reset, g_cs_n, g_wr_n, g_rd_n, g_convst,
                         g_db, source, busy_mode, frst_pattern, 5'd0, g_busy, g_frstdata);
    light_lock_top #(.SIM_FAST(1)) g_dut(
        .sys_clk(clk), .sys_rst_n(rst_n), .adc_d(adc_d), .adc_clk(), .adc_otr(otr),
        .uart_rx(1'b1), .uart_tx(), .ad7606_db(g_db), .ad7606_os(g_os),
        .ad7606_reset(g_reset), .ad7606_rd_n(g_rd_n), .ad7606_wr_n(g_wr_n), .ad7606_cs_n(g_cs_n),
        .ad7606_stby_n(g_stby_n), .ad7606_convst(g_convst), .ad7606_busy(g_busy),
        .ad7606_frstdata(g_frstdata), .adc_oeb_n(), .adc_pdn(),
        .da1_data(), .da1_clk(), .da1_wrt(), .da2_data(), .da2_clk(), .da2_wrt(),
        .led_heartbeat(), .led_status(), .seg_sel_n(), .seg_n()
    );


    integer ch2_writes=0,checks=0;
    reg [15:0] v;
    reg [13:0] held;
    time t0,delay_ns;
    always @(posedge dut.da2_clk) if(rst_n) ch2_writes=ch2_writes+1;
    always @(negedge clk) if(rst_n) begin
        checks=checks+1;
        if({dut.da1_data,dut.da1_clk,dut.da1_wrt,dut.pi_integ,dut.sp_active,dut.pi_enable} !==
           {g_dut.da1_data,g_dut.da1_clk,g_dut.da1_wrt,g_dut.pi_integ,g_dut.sp_active,g_dut.pi_enable})
           $fatal(1,"CH1 changed during CH2 traffic at %0t",$time);
    end
    task cycles(input integer n);
        begin repeat(n) @(posedge adc_clk); #65; end
    endtask
    task checkreg(input [7:0] a,input [15:0] expected);
        begin host.read_reg(a,"dual",v);if(v!==expected)$fatal(1,"addr %h got %h expected %h",a,v,expected);end
    endtask
    initial begin
        repeat(4) @(negedge clk); #2; rst_n=1; feedback=8304;
        @(posedge dut.target_ready);
        source=raw_at_uw(4000);
        @(posedge dut.pi_enable);
        cycles(12); feedback=8761;
        cycles(50);
        if(dut.sp_active!==8761 || dut.dac_code_now<=545 || dut.dac_code_now>=15851 || dut.frozen)
            $fatal(1,"unable to establish test point");
        feedback=8759;
        @(posedge adc_clk); t0=$time;
        @(posedge dut.da1_clk); delay_ns=$time-t0;
        if(delay_ns!=100)$fatal(1,"ADC to CLK latency %0d",delay_ns);
        feedback=8761;
        feedback2=16383; adc2.source2=0; cycles(100);
        feedback2=8304; cycles(10);
        if(ch2_writes!=1 || dut.da2_data!==545 || !dut.read_ch2 || !dut.u_loop2.armed || dut.u_loop2.enable) $fatal(1,"standby is not static");
        checkreg('h4e,16'hF628);
        checkreg('h34,16'hF628); checkreg('h11,2); checkreg('h1b,40305); checkreg('h47,52232);
        host.write_reg('h80,0); checkreg('h80,0);
        checkreg('h40,1); // automatic even while waiting for the first setpoint
        host.write_reg('h40,0);
        adc2.source2=104858; cycles(100);
        checkreg('h40,0); checkreg('h44,545);
        if(dut.read_ch2) $fatal(1,"manual stop did not latch");
        host.write_reg('h4A,8192);
        checkreg('h44,8192);
        host.write_reg('h40,16'hD502);
        host.write_reg('h42,9000);
        host.write_reg('h40,16'hA5B2);
        wait(dut.u_loop2.armed);
        cycles(12); feedback2=9000;
        cycles(25);
        if(dut.da2_data<=545 || dut.da2_data>=15851) $fatal(1,"digital acquisition");
        checkreg('h40,1);checkreg('h4a,545);
        host.write_reg('h46,16'h8100);checkreg('h46,16'h8900);
        host.write_reg('h42,0);checkreg('h44,545);
        host.write_reg('h40,0);
        host.write_reg('h48,8304);host.write_reg('h49,12304);host.write_reg('h4C,40000);
        adc2.source2=51211; feedback2=10280;
        host.write_reg('h40,16'hA502);
        wait(dut.u_loop2.enable);
        cycles(15); feedback2=10304;
        checkreg('h42,10304);
        cycles(30);
        held=dut.dac_code2_now;
        if(held<=545 || held>=15851 || !dut.u_loop2.enable) $fatal(1,"analog acquisition %0d",held);
        repeat(50) begin
            feedback=8759; feedback2=10306; cycles(1);
            feedback=8763; feedback2=10302; cycles(1);
        end
        feedback=8761; feedback2=10304; cycles(20);
        held=dut.dac_code2_now;
        feedback2=8304;cycles(520);
        if(!dut.u_loop2.lost || dut.dac_code2_now!==held) $fatal(1,"dark hold");
        feedback2=10304;cycles(20);
        if(dut.u_loop2.frozen || dut.u_loop2.lost) $fatal(1,"recovery");
        adc2.source2=-4000;cycles(50);checkreg('h42,8304);checkreg('h44,545);
        adc2.source2=120000;cycles(50);checkreg('h42,12304);
        adc2.bad_second=1;cycles(50);
        if(!dut.ch2_fault || !dut.u_loop2.trip || dut.dac_code2_now!==545 || dut.adc2_fault)
            $fatal(1,"CH2 fault not isolated");
        adc2.bad_second=0;cycles(50);checkreg('h40,1);
        if(!dut.u_loop2.trip || dut.dac_code2_now!==545) $fatal(1,"stale restart");
        adc2.source2=0;cycles(50);
        if(dut.u_loop2.trip || dut.u_loop2.enable) $fatal(1,"zero after trip");
        adc2.source2=51211;cycles(50);
        if(!dut.u_loop2.enable) $fatal(1,"failed restart after zero");
        host.write_reg('h40,0);cycles(25);
        if(dut.read_ch2 || dut.da2_data!==545) $fatal(1,"stop");
        host.write_reg('h42,9500);host.write_reg('h40,16'hA5B2);cycles(30);
        feedback2=0;cycles(5);
        if(dut.u_loop2.armed || dut.dac_code2_now!==545) $fatal(1,"PD rail shutdown");
        $display("REVISION_PASS dual independent stop/arm raw V2 faults dark recovery idle 1 write CH1 equal cycles=%0d ADC_edge_to_DAC_ns=%0d",checks,delay_ns);
        $finish;
    end
    initial begin #80000000; $fatal(1,"timeout");end
endmodule
