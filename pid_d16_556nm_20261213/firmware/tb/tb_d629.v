`timescale 1ns/1ps
module tb_d629;
reg clk=0, rst=0, tick=0,en=1,clear=0,start=0,freeze=0,pol=1;
reg [13:0] y=8530, sp=8530, bias=5500;
reg [15:0] kp=16'h8380,ki=16'h9333;
reg [10:0] cfg=0;
wire [13:0] a,b;
wire signed [15:0] ea,eb;
wire signed [31:0] ia,ib;
wire ia_lim,ib_lim,oa_lim,ob_lim;
always #10 clk=~clk;
pi_ctrl golden(clk,rst,tick,en,clear,start,y,sp,bias,kp,ki,32'd6000000,14'd545,14'd8200,pol,freeze,a,ea,ia,ia_lim,oa_lim,1'b0);
pid_ch1 trial(cfg,clk,rst,tick,en,clear,start,y,sp,bias,kp,ki,32'd6000000,14'd545,14'd8200,pol,freeze,b,eb,ib,ib_lim,ob_lim,1'b0);
task sample(input [13:0] code);
 begin
  @(negedge clk); tick=1; y=code;
  @(negedge clk); tick=0;
  repeat(4) @(negedge clk);
 end
endtask
task expect_output(input [13:0] desired);
 if (b!==desired) $fatal(1,"D expected output %d got %d",desired,b);
endtask
integer i;
initial begin
 repeat(4) @(negedge clk); rst=1;
 for (i=0;i<10000;i=i+1) begin
   start=i%107==0; pol=i%397<197; freeze=i%109<8; en=i%260!=0; clear=i%111==0;
   sample($random);
   if ({a,ea,ia,ia_lim,oa_lim} !== {b,eb,ib,ib_lim,ob_lim}) $fatal(1,"D=0 mismatch at %d",i);
 end
 cfg={3'd2,8'd64}; kp=16'h8000;ki=16'h8000; pol=1; en=1; clear=0; freeze=0;
 start=1; sample(8530); start=0;
 sample(8530);expect_output(5500);
 sample(8594);expect_output(5500);
 sample(8594);expect_output(5372);
 sample(8594);expect_output(5404);
 sample(8594);expect_output(5428);
 freeze=1;sample(20);expect_output(5428);
 freeze=0;sample(8700);expect_output(5500);
 sp=9000;sample(8700);expect_output(5500);
 sample(8636);expect_output(5500);
 sample(8636);expect_output(5628);
 pol=0;sample(8636);expect_output(5404);
 pol=1;sample(16383);sample(16383);expect_output(545);
 sample(0);sample(0);expect_output(8200);
 $display("REVISION_PASS D=0 10000 matches, D signs, delay, decay, hold, limits and setpoint kick");
 $finish;
end
endmodule
