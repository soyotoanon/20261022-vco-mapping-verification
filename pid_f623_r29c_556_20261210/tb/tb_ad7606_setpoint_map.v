`timescale 1ns/1ps
module tb_ad7606_setpoint_map;
    `include "zotino_stimulus.vh"
    reg clk=0, rst_n=0, valid_in=0;
    always #10 clk=~clk;
    reg signed [17:0] raw=0;
    localparam integer fs=40000;
    wire [13:0] sp;
    wire valid_out;
    ad7606_setpoint_map dut(.sys_clk(clk), .sys_rst_n(rst_n), .ch1_raw18(raw),
        .digital_mode(1'b0), .digital_write(1'b0), .digital_uw(16'd0), .flush(1'b0), .adc2_valid_pulse(valid_in), .sp_analog(sp), .sp_valid_out(valid_out));

    reg [13:0] meter_code=0;
    reg measure=0;
    wire [19:0] power_units;
    wire display_valid;
    power_display_piecewise #(.UPDATE_CYCLES(1)) meter(.clk(clk), .rst_n(rst_n),
        .pi_code(meter_code), .sample_valid(measure), .feedback_channel(1'b0), .otr(1'b0),
        .power_units(power_units), .display_valid(display_valid),
        .seg_sel_n(), .seg_n(), .display_bcd(), .display_frame_valid());
    reg [19:0] forward_power [8302:13125];
    function integer target_power(input integer sample);
        integer p;
        begin
            p = $rtoi((sample - Z0) * 400000.0 / (Z10-Z0) + 0.5);
            target_power = p<0 ? 0 : p>fs*10 ? fs*10 : p;
        end
    endfunction

    reg valid_d1=0, valid_d2=0;
    integer p1, p2, code1, code2, previous_sp=8304, worst=0;
    task push(input signed [17:0] sample, input fire, input integer expected_code);
        integer error, expected_u;
        begin
            @(negedge clk); raw=sample; valid_in=fire;
            @(posedge clk); #1;
            if (fire) begin
                expected_u = $rtoi((sample - Z0) * 40000.0 / (Z10-Z0) + 0.5);
                if (expected_u<0) expected_u=0;
                if (expected_u>40000) expected_u=40000;
                error = $signed({1'b0,dut.target_uw}) - expected_u;
                if (^dut.target_uw===1'bx || error < -1 || error > 1)
                    $fatal(1,"raw=%0d target=%0d expected=%0d",sample,dut.target_uw,expected_u);
                error = $signed({1'b0,dut.p_units}) - target_power(sample);
                if (^dut.p_units===1'bx || error < -1 || error > 1)
                    $fatal(1,"raw=%0d p_units=%0d",sample,dut.p_units);
            end
            if (valid_out!==valid_d2) $fatal(1,"Unexpected map latency");
            if (valid_out) begin
                if (^sp===1'bx || sp<8304 || sp>13123 || (code2>=0 && sp!=code2))
                    $fatal(1,"P=%0d expected code %0d, got %0d",p2,code2,sp);
                error = $signed({1'b0,forward_power[sp]}) - p2;
                if (error<0) error=-error;
                if (error>worst) worst=error;
                if (error>200 || p2<forward_power[sp-2] || p2>forward_power[sp+2])
                    $fatal(1,"Round trip at P=%0d y=%0d error=%0d",p2,sp,error);
            end else if (sp!==previous_sp) $fatal(1,"Setpoint changed without valid");
            previous_sp=sp;
            valid_d2=valid_d1; p2=p1; code2=code1;
            valid_d1=fire; p1=target_power(sample); code1=expected_code;
        end
    endtask

    integer n, seed=618, random_raw, fire;
    initial begin
        repeat(3) @(negedge clk); rst_n=1;
        // Measure the actual forward RTL once per AD9248 code, with two guard
        // codes at either end for the independent two-LSB check.
        for (n=8302; n<=13125; n=n+1) begin
            @(negedge clk); meter_code=n; measure=1;
            @(negedge clk); measure=0;
            repeat(3) @(negedge clk);
            if (display_valid!==1 || ^power_units===1'bx) $fatal(1,"Invalid display at y=%0d",n);
            forward_power[n]=power_units;
        end
        push(-131072,1,8304); push(Z0-1,1,8304); push(Z0,1,8304);
        push(raw_at_uw(100),1,8315); push(raw_at_uw(200),1,8326); push(raw_at_uw(400),1,8348);
        push(raw_at_uw(500),1,8359); push(raw_at_uw(800),1,8392); push(raw_at_uw(1000),1,8414);
        push(raw_at_uw(4000),1,8761); push(raw_at_uw(10000),1,9468);
        push(raw_at_uw(20000),1,10671); push(Z10,1,13123); push(131071,1,13123);
        for (n=-131072; n<=131071; n=n+1) push(n,1,-1);
        push(0,0,-1); push(0,0,-1);
        for (n=0; n<1000; n=n+1) begin
            random_raw=$random(seed); fire=$random(seed); push(random_raw,fire[0],-1);
        end
        push(0,0,-1); push(0,0,-1);
        $display("REVISION_PASS ad7606_setpoint_map signed_codes=262144 full_scale_uw=40000 max_error_units=%0d",worst);
        $finish;
    end
    initial begin #20000000; $fatal(1,"map test timeout"); end
endmodule
