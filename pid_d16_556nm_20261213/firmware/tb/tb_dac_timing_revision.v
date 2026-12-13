`timescale 1ns/1ps
module tb_dac_timing_revision;
reg clk=0; always #10 clk=~clk;
reg rst=0;
reg [13:0] d1=8192,d2=8192;
wire [13:0] q1,q2,snap,snap2;
wire c1,c2,w1,w2;
dac_drv dut(clk,rst,d1,d2,q1,c1,w1,q2,c2,w2,snap,snap2);
dac_lane_check a(rst,q1,w1,c1,snap);
dac_lane_check b(rst,q2,w2,c2,snap2);
integer n,seed=71,old_count;
task check_output;
begin
 if(a.analog1!==(d1<545?545:d1>15851?15851:d1) ||
    b.analog1!==(d2<545?545:d2>15851?15851:d2))
   $fatal(1,"DAC latch mismatch %h/%h requested %h/%h",a.analog1,b.analog1,d1,d2);
end
endtask
initial begin
 #30;@(negedge clk);rst=1;
 repeat(6)@(negedge clk);check_output;
 for(n=0;n<2000;n=n+1)begin
   d1=n[0]?14'h2000:14'h1fff;
   d2=n[0]?14'h3fff:14'h0000;
   repeat(6)@(negedge clk);check_output;
 end
 for(n=0;n<2000;n=n+1)begin
   d1=$random(seed);d2=$random(seed);
   repeat(6)@(negedge clk);check_output;
 end
 d1=8224;d2=8191;repeat(6)@(negedge clk);check_output;
 old_count=b.updates;
 repeat(100)begin d1=$random(seed);repeat(5)@(negedge clk);end
 if(b.updates!=old_count)$fatal(1,"idle CH2 clock");
 old_count=a.updates;
 repeat(100)begin d2=$random(seed);repeat(5)@(negedge clk);end
 if(a.updates!=old_count)$fatal(1,"idle CH1 clock");
 old_count=a.updates+b.updates;repeat(545)@(negedge clk);
 if(a.updates+b.updates!=old_count)$fatal(1,"static code causes unnecessary strobes");
 if(a.writes!=a.updates || b.writes!=b.updates)$fatal(1,"unflushed input latch");
 repeat(50)begin d1=$random(seed);d2=$random(seed);@(negedge clk);end
 repeat(6)@(negedge clk);check_output;
 $display("REVISION_PASS tb_dac_timing_revision checked_8.333MSPS=4001 writes=%0d updates=%0d",a.writes+b.writes,a.updates+b.updates);
 $finish;
end
initial begin #2000000;$fatal(1,"timeout");end
endmodule

module dac_lane_check(input rst,input [13:0] q1,input w1,c1,input [13:0] snap);
time data_time=0,wtime=0,ctime=0;
integer writes=0,updates=0;
reg [13:0] latch1,analog1;
always @(q1) begin
 if(rst && wtime>0 && $time-wtime<20)$fatal(1,"data hold violation");
 data_time=$time;
end
always @(posedge w1) if(rst)begin
 if($time-data_time<20)$fatal(1,"data setup violation");
 if(c1!==0)$fatal(1,"invalid WRT phase");
 latch1=q1;wtime=$time;writes=writes+1;
end
always @(negedge w1) if(rst && wtime>0)
 if($time-wtime<20)$fatal(1,"short WRT pulse");
always @(posedge c1) if(rst)begin
 if($time-wtime<20)$fatal(1,"CLK not separated from WRT");

 analog1=latch1;ctime=$time;updates=updates+1;
 #1;if(snap!==analog1)$fatal(1,"snapshot not at DAC latch stage");
end
always @(negedge c1) if(rst && ctime>0)
 if($time-ctime<20)$fatal(1,"short CLK pulse");
endmodule
