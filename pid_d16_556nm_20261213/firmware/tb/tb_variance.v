`timescale 1ns/1ps
module tb_variance;
    reg clk=0,rst=0,clr=0,tick=0;
    reg [4:0] lg=0;
    reg [13:0] x=0;
    wire [15:0] mean,v;
    wire [45:0] sum,var_full;
    always #10 clk=~clk;
    adc_stats dut(.sys_clk(clk),.sys_rst_n(rst),.tick(tick),.enable(1'b1),.clr(clr),
        .log2_n(lg),.sample(x),.sum_out(sum),.var_out(var_full),.mean(mean),.var_q4(v));
    integer k;
    task window(input integer n,input integer a,input integer b);
        integer expected;
        begin
            lg=n; tick=1;
            for(k=0;k<(1<<n);k=k+1) begin
                x=k%2?b:a; @(negedge clk);
            end
            tick=0;repeat(5) @(negedge clk);
            // For equally weighted a,b, sigma^2=(a-b)^2/4.
            expected=n==0?0:4*(a-b)*(a-b);
            if(var_full!==expected || v!==(expected>65535?65535:expected) ||
               mean!==(n==0?a:(a+b)/2)) $fatal(1,"variance n=%0d a=%0d b=%0d mean=%0d q4=%0d full=%0d",n,a,b,mean,v,var_full);
        end
    endtask
    initial begin
        repeat(3) @(negedge clk);rst=1;
        window(12,9000,9001);window(12,16383,16383);window(0,8345,0);
        window(1,0,16383);window(2,1,4);window(16,16382,16383);
        lg=4; tick=1; x=55;repeat(6) @(negedge clk); window(2,12001,12004);
        lg=2; tick=1; x=100;repeat(4) @(negedge clk);tick=0;clr=1;@(negedge clk);clr=0;repeat(8) @(negedge clk);
        if(v!==0 || mean!==0) $fatal(1,"late result after clear");
        $display("REVISION_PASS F624 variance alternating_9000_9001=4 constant fullscale small_and_large_windows resize clear");
        $finish;
    end
endmodule
