// Check that changing PI and sine at once does not issue partial DAC updates.
`timescale 1ns/1ps
module tb_injection_rate;
    reg clk=0, rst=0, valid=0, we=0;
    always #10 clk=~clk;
    reg [5:0] addr=0;
    reg [15:0] wdata=0;
    reg [13:0] pi=8000;
    wire [13:0] code,latched;
    wire update;
    performance_probe #(.AW(5)) probe(.clk(clk),.rst_n(rst),.sample_valid(valid),
        .sample(14'd9000),.control_code(pi),.out_min(14'd545),.out_max(14'd15851),
        .fault(1'b0),.active(1'b1),.we(we),.addr(addr),.wdata(wdata),.output_code(code));
    dac_port lane(.sys_clk(clk),.sys_rst_n(rst),.requested(code),
                  .dac_clk(update),.snapshot(latched));
    // A new PI value always becomes available at the tick.
    always @(posedge clk) if(valid) pi <= (pi==8000)?8500:8000;
    task wr(input [5:0] a,input [15:0] v);
      begin @(negedge clk); addr=a; wdata=v; we=1; @(negedge clk); we=0;end
    endtask
    integer i,writes=0,wrong=0,expected;
    reg check=0;
    always @(posedge update) if(check) writes=writes+1;
    initial begin
        repeat(5) @(negedge clk); rst=1;
        wr(6'h31,64); wr(6'h32,0); wr(6'h33,16'h0400); wr(6'h30,1);
        repeat(8) @(negedge clk);
        for(i=0;i<1032;i=i+1) begin
            if(i==8) check=1;
            valid=1; @(negedge clk); valid=0;
            repeat(5) @(negedge clk);
            expected = $rtoi($floor(64.0*$sin(6.283185307179586*(i%64)/64.0)));
            if (check && (latched!==code || $signed({1'b0,latched})-$signed({1'b0,pi})-expected>1 ||
                         $signed({1'b0,latched})-$signed({1'b0,pi})-expected< -1)) wrong=wrong+1;
        end
        $display("injection updates=%0d/1024 stale=%0d",writes,wrong);
        if(wrong || writes!=1024) $fatal(1,"split PI/sine updates");
        $display("REVISION_PASS injection 8.333 MSPS 1024 paired PI and sine codes");
        $finish;
    end
endmodule
