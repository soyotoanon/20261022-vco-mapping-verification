`timescale 1ns/1ps
// Isolated driver simulation only, never set a live FPGA divider with this test.
// Includes a modeled 10 ns pin delay. No PCB or optical response is simulated.
module tb_divider_rates;
    reg clk=0,rst=0;
    always #10 clk=~clk;
    reg [15:0] half_period=4;
    wire [13:0] a,b;
    wire va,vb,adc_clk,ca,cb;
    reg [13:0] pin=0;
    integer na,nb,la,lb;
    reg [13:0] y1,y2;
    always @(posedge adc_clk) if(rst) begin
        y1=y1+1; #10; pin=y1^14'h1fff;
    end
    always @(negedge adc_clk) if(rst) begin
        y2=y2-1; #10; pin=y2^14'h1fff;
    end
    adc_drv #(.HALF_W(16)) dut(.sys_clk(clk),.sys_rst_n(rst),.half_period(half_period),
        .adc_d_pin(pin),.adc_otr_pin(1'b0),.clear_otr(1'b0),.adc_clk(adc_clk),
        .sample(a),.sample2(b),.sample_valid(va),.sample2_valid(vb));
    dac_drv dac(.sys_clk(clk),.sys_rst_n(rst),.data1(a),.data2(b),.da1_clk(ca),.da2_clk(cb));
    always @(posedge ca) if(rst) la=la+1;
    always @(posedge cb) if(rst) lb=lb+1;
    always @(negedge clk) if(rst) begin
        if(va) begin
            na=na+1;
            if(a!==y1) $fatal(1,"A capture mismatch");
        end
        if(vb) begin
            nb=nb+1;
            if(b!==y2) $fatal(1,"B capture mismatch");
        end
    end
    task check_rate(input [15:0] divider, input integer expected);
        integer na0,nb0,la0,lb0;
        begin
            @(negedge clk);#1;rst=0;
            repeat(5)@(negedge clk);
            #1;half_period=divider;na=0;nb=0;la=0;lb=0;y1=8304;y2=12000;rst=1;
            repeat(100)@(negedge clk);#1;
            na0=na;nb0=nb;la0=la;lb0=lb;
            repeat(1200)@(negedge clk);#1; // 24 us
            if (na-na0!=expected || nb-nb0!=expected || la-la0!=expected || lb-lb0!=expected)
                $fatal(1,"lost update at divider %0d",divider);
            $display("DIVIDER_MODEL half=%0d 24us_ADC_A_B=%0d/%0d DAC_A_B=%0d/%0d",
                divider,na-na0,nb-nb0,la-la0,lb-lb0);
        end
    endtask
    initial begin
        check_rate(4,120);check_rate(3,150);check_rate(2,200);check_rate(1,300);
        $display("REVISION_PASS isolated ADC/DAC digital cadence 5 6.25 8.333 12.5 MSPS, F628 uses 8.333 MSPS");
        $finish;
    end
    initial begin #300000;$fatal(1,"timeout");end
endmodule
